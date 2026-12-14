import 'package:material_ui/material_ui.dart';
import 'package:xml/xml.dart';
import '../fsk_singleton.dart';
import '../logging.dart';
import '../gpu/fsk_texture_manager.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;


/// A data class that holds rendering information for a single character
/// in a [TextureFont].
class CharInfo {
  /// A flag indicating if the character exists in the font.
  final bool isCharAvailable;

  /// The rectangular region of the character within the font's texture atlas.
  final Rect region;

  /// The horizontal offset to apply to the character when rendering.
  final double xOffset;

  /// The vertical offset to apply to the character from the baseline.
  final double yOffset;

  /// The horizontal distance to advance the cursor after rendering this character.
  final double xAdvance;

  CharInfo(
    this.isCharAvailable,
    this.region,
    this.xOffset,
    this.yOffset,
    this.xAdvance,
  );

  @override
  String toString() {
    return 'CharInfo{isCharAvailable: $isCharAvailable, region: $region, xOffset: $xOffset, yOffset: $yOffset, xAdvance: $xAdvance}';
  }
}

/// Represents a texture-based font, loaded from an XML `.fnt` file.
///
/// This class holds the font's metrics, character information, kerning pairs,
/// and the associated texture.
class TextureFont extends ChangeNotifier with LoggableClass {
  /// The name of the font.
  final String name;

  /// The height of a line of text in this font.
  final double lineHeight;

  /// The distance from the top of a line to the baseline of the characters.
  final double baseline;

  /// The width of the texture atlas.
  final double scaleW;

  /// The height of the texture atlas.
  final double scaleH;

  /// A map of character strings to their corresponding [CharInfo] data.
  final Map<String, CharInfo> chars;

  /// A nested map for efficient kerning lookups.
  /// The outer key is the first character's code unit, the inner key is the
  /// second character's code unit, and the value is the kerning amount.
  final Map<int, Map<int, double>> kerningPairs;

  /// The WebGL texture containing the rendered font characters (the texture atlas).
  /// This is null until [loadFontTexture] is called and completes.
  FskTextureInfo? textureInfo;

  /// Returns true if the font's metrics and texture have been loaded and are ready for use.
  bool get isInitialized => (textureInfo != null &&
      textureInfo!.isLoaded &&
      textureInfo!.texture != null);

  /// Metadata for self-healing/reloading
  String? _lastTextureName;
  bool _lastGenerateMipmaps = false;
  bool _isReloading = false;

  /// Creates a new TextureFont.
  TextureFont(
    this.name,
    this.lineHeight,
    this.baseline,
    this.scaleW,
    this.scaleH,
    this.chars,
    this.kerningPairs,
  );

  Future<void> loadFontTexture(String textureName, {bool generateMipmaps = false}) async {
    _lastTextureName = textureName;
    _lastGenerateMipmaps = generateMipmaps;

    try {
      // Ensure FSK is fully initialized before attempting to create GPU textures.
      // This ensures the underlying gpuContext is ready.
      if (FSK().state != FskState.initialized) {
        logInfo("Waiting for FSK initialization before loading font texture: $textureName");
        await FSK().init();
      }

      // Updated to utilize Flutter GPU sampling and texture structures
      final info = await FSK().textureManager.createTextureFromAsset(
        name,
        textureName,
        minFilter: gpu.MinMagFilter.linear,
        magFilter: gpu.MinMagFilter.linear,
        mipFilter: generateMipmaps ? gpu.MipFilter.linear : gpu.MipFilter.nearest,
        wrapS: gpu.SamplerAddressMode.clampToEdge,
        wrapT: gpu.SamplerAddressMode.clampToEdge,
        generateMipmaps: generateMipmaps,
        maxAnisotropy: generateMipmaps ? 4 : 1, // Anisotropy requires mipmaps to be effective
      );

      textureInfo = info;

      if (isInitialized) {
        logVerbose("Loaded font texture into Flutter GPU: $textureName");
      } else {
        logError("Font texture loaded but failed initialization check: $textureName");
      }
      notifyListeners();
    } catch (e) {
      logError("Failed loading $textureName into Flutter GPU: $e");
      notifyListeners();
      rethrow;
    }
  }

  /// Triggers a reload of the font texture if it's currently uninitialized.
  /// This is used as a self-healing mechanism for race conditions.
  Future<void> reload() async {
    if (isInitialized || _isReloading || _lastTextureName == null) return;
    
    _isReloading = true;
    logInfo("Triggering background font reload for '$name'...");
    
    try {
      await loadFontTexture(_lastTextureName!, generateMipmaps: _lastGenerateMipmaps);
    } catch (e) {
      logError("Background reload for font '$name' failed: $e");
    } finally {
      _isReloading = false;
    }
  }

  /// Factory constructor to load and parse a TextureFont from an XML string.
  factory TextureFont.fromXml(String name, String xmlString) {
    final document = XmlDocument.parse(xmlString);

    final commonElement = document.findAllElements('common').first;
    final lineHeight = int.parse(commonElement.getAttribute('lineHeight')!);
    final base = int.parse(commonElement.getAttribute('base')!);
    final scaleW = int.parse(commonElement.getAttribute('scaleW')!);
    final scaleH = int.parse(commonElement.getAttribute('scaleH')!);

    final chars = <String, CharInfo>{};
    final charElements = document.findAllElements('char');
    for (final charElement in charElements) {
      final id = int.parse(charElement.getAttribute('id')!);
      final x = int.parse(charElement.getAttribute('x')!);
      final y = int.parse(charElement.getAttribute('y')!);
      final width = int.parse(charElement.getAttribute('width')!);
      final height = int.parse(charElement.getAttribute('height')!);
      final xOffset = int.parse(charElement.getAttribute('xoffset')!);
      final yOffset = int.parse(charElement.getAttribute('yoffset')!);
      final xAdvance = int.parse(charElement.getAttribute('xadvance')!);

      chars.putIfAbsent(
        String.fromCharCode(id),
        () => CharInfo(
          true,
          Rect.fromLTWH(
            x.toDouble(),
            y.toDouble(),
            width.toDouble(),
            height.toDouble(),
          ),
          xOffset.toDouble(),
          yOffset.toDouble(),
          xAdvance.toDouble(),
        ),
      );
    }

    final kerningPairs = <int, Map<int, double>>{};
    final kerningElements = document.findAllElements('kerning');
    for (final kerningElement in kerningElements) {
      final first = int.parse(kerningElement.getAttribute('first')!);
      final second = int.parse(kerningElement.getAttribute('second')!);
      final amount = int.parse(kerningElement.getAttribute('amount')!);

      final innerMap = kerningPairs.putIfAbsent(first, () => {});
      innerMap[second] = amount.toDouble();
    }

    return TextureFont(
      name,
      lineHeight.toDouble(),
      base.toDouble(),
      scaleW.toDouble(),
      scaleH.toDouble(),
      chars,
      kerningPairs,
    );
  }

  /// Returns the kerning amount between two character codes.
  /// Returns 0.0 if no specific kerning is defined for the pair.
  double kerningForPair(int first, int second) {
    return kerningPairs[first]?[second] ?? 0.0;
  }

  /// Calculates the total width of a string if rendered with this font.
  double widthOfString(String str) {
    double lineLength = 0.0;

    for (int i = 0; i < str.length; i++) {
      final CharInfo? charInfo = chars[str[i]];

      double kerning = 0.0;

      if (charInfo != null) {
        if ((i + 1) < str.length) {
          kerning = kerningForPair(str.codeUnitAt(i), str.codeUnitAt(i + 1));
        }
        lineLength += charInfo.xAdvance + kerning;
      }
    }
    return lineLength;
  }

  /// Calculates the size of the bounding box for a single line of text.
  Size sizeOfString(String str) {
    return Size(widthOfString(str), lineHeight);
  }
}

import 'package:material_ui/material_ui.dart' hide Matrix4;
import 'package:fsk/fsk.dart';
import 'package:vector_math/vector_math.dart' as vm;

class CheckerBoardScene extends FskScene {
  CheckerBoardScene({super.navigationDelegate,super.clearColor=Colors.white});

  @override
  Future<void> onInit() async {
    await super.onInit();
    skinSize = const Size(500, 500);

    // Create a ReferenceBox that matches the 2D layout expectation (Origin at 0,0)
    final refBox = ReferenceBox(
      vm.Vector3.zero(),
      vm.Vector3(500, 0, 0),
      vm.Vector3(0, 500, 0),
      vm.Vector3(0, 0, 1),
    );

    final checkerQuad = FskQuad(
      'checker',
      this,
      refBox,
      const Rect.fromLTWH(0, 0, 1, 1),
      shaderMaterial: FskShaderMaterial.checkerboard,
    );

    final uniforms = checkerQuad.uniforms as CheckerBoardUniforms;
    uniforms.patternColor1 = Colors.red;
    uniforms.patternColor2 = Colors.green;
    uniforms.useTexture = false;
    uniforms.patternScale = 50;

    addNode(checkerQuad);
  }
}

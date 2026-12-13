import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Fills the viewport after laying out the heading and controls. The stage's
/// minimum height lets the surrounding scroll view handle shorter screens.
class PortraitStageLayout extends MultiChildRenderObjectWidget {
  PortraitStageLayout({
    super.key,
    required this.viewportHeight,
    required this.minimumStageHeight,
    required Widget heading,
    required Widget stage,
    required Widget controls,
  }) : super(children: [heading, stage, controls]);

  final double viewportHeight;
  final double minimumStageHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPortraitStageLayout(viewportHeight, minimumStageHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPortraitStageLayout renderObject,
  ) =>
      renderObject.updateHeights(viewportHeight, minimumStageHeight);
}

class _StageParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderPortraitStageLayout extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _StageParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _StageParentData> {
  _RenderPortraitStageLayout(this._viewportHeight, this._minimumStageHeight);

  double _viewportHeight;
  double _minimumStageHeight;

  void updateHeights(double viewportHeight, double minimumStageHeight) {
    if (_viewportHeight == viewportHeight &&
        _minimumStageHeight == minimumStageHeight) {
      return;
    }
    _viewportHeight = viewportHeight;
    _minimumStageHeight = minimumStageHeight;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _StageParentData) {
      child.parentData = _StageParentData();
    }
  }

  @override
  void performLayout() {
    final heading = firstChild!;
    final stage = childAfter(heading)!;
    final controls = lastChild!;
    final width = constraints.maxWidth;
    final textConstraints = BoxConstraints.tightFor(width: width);
    heading.layout(textConstraints, parentUsesSize: true);
    controls.layout(textConstraints, parentUsesSize: true);
    final stageHeight = math.max(
      _minimumStageHeight,
      _viewportHeight - heading.size.height - controls.size.height,
    );
    stage.layout(BoxConstraints.tightFor(width: width, height: stageHeight));
    (stage.parentData! as _StageParentData).offset =
        Offset(0, heading.size.height);
    (controls.parentData! as _StageParentData).offset =
        Offset(0, heading.size.height + stageHeight);
    size = constraints.constrain(
      Size(width, heading.size.height + stageHeight + controls.size.height),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

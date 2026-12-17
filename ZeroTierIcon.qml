import QtQuick
import QtQuick.Shapes

// ZeroTier's mark, a bar over a ring on a stem, redrawn in the theme's color.
// The mark is a trademark of ZeroTier, Inc.
Item {
  id: root

  property real iconSize: 24
  property color color: "white"

  implicitWidth: iconSize
  implicitHeight: iconSize

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      scale: Qt.size(root.iconSize / 96, root.iconSize / 96)
      strokeColor: root.color
      strokeWidth: 10 * root.iconSize / 96
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      PathSvg { path: "M 9 6 L 87 6 M 48 6 L 48 31 M 48 70 L 48 90 M 28.5 50.5 A 19.5 19.5 0 1 1 67.5 50.5 A 19.5 19.5 0 1 1 28.5 50.5 Z" }
    }
  }
}

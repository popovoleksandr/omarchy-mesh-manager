import QtQuick
import QtQuick.Shapes

// The honeycomb of Hyperboria, the public cjdns network, redrawn in the theme's
// color: the three bright cells solid lines, the others fainter.
Item {
  id: root

  property real iconSize: 24
  property color color: "white"

  // A cell around (x, y), point up.
  function cell(x, y) {
    return "M " + x + " " + (y - 17) + " l 14.7 8.5 l 0 17 l -14.7 8.5 l -14.7 -8.5 l 0 -17 Z "
  }

  implicitWidth: iconSize
  implicitHeight: iconSize

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      scale: Qt.size(root.iconSize / 120, root.iconSize / 120)
      strokeColor: Qt.rgba(root.color.r, root.color.g, root.color.b, root.color.a * 0.45)
      strokeWidth: 8 * root.iconSize / 120
      fillColor: "transparent"
      joinStyle: ShapePath.MiterJoin
      PathSvg { path: root.cell(40.5, 26) + root.cell(21, 60) + root.cell(99, 60) + root.cell(79.5, 94) }
    }
    ShapePath {
      scale: Qt.size(root.iconSize / 120, root.iconSize / 120)
      strokeColor: root.color
      strokeWidth: 8 * root.iconSize / 120
      fillColor: "transparent"
      joinStyle: ShapePath.MiterJoin
      PathSvg { path: root.cell(79.5, 26) + root.cell(60, 60) + root.cell(40.5, 94) }
    }
  }
}

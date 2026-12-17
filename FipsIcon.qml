import QtQuick
import QtQuick.Shapes

// The mesh of the FIPS logo, redrawn in the theme's color with fewer nodes, so
// it reads at this size. After docs/logos/fips_logo.png from jmcorgan/fips, MIT:
// see LICENSES/MIT-fips.txt.
Item {
  id: root

  property real iconSize: 24
  property color color: "white"

  readonly property var nodes: [[350, 50], [300, 205], [400, 205], [120, 290], [610, 290], [350, 400], [195, 440], [515, 440],
    [60, 545], [650, 545], [245, 610], [455, 610], [130, 735], [570, 735], [350, 765]]
  readonly property var links: [[0, 1], [0, 2], [1, 2], [1, 3], [2, 4], [1, 5], [2, 5], [3, 6], [4, 7], [3, 8], [4, 9], [5, 6], [5, 7],
    [1, 6], [2, 7], [6, 8], [7, 9], [5, 10], [5, 11], [6, 10], [7, 11], [8, 12], [9, 13], [10, 12], [11, 13], [10, 14], [11, 14], [12, 14],
    [13, 14], [10, 11]]

  implicitWidth: iconSize
  implicitHeight: iconSize

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      scale: Qt.size(root.iconSize / 810, root.iconSize / 810)
      strokeColor: Qt.rgba(root.color.r, root.color.g, root.color.b, root.color.a * 0.6)
      strokeWidth: 20 * root.iconSize / 810
      fillColor: "transparent"
      PathSvg {
        path: root.links.map(function(link) {
          return "M " + (root.nodes[link[0]][0] + 50) + " " + root.nodes[link[0]][1] + " L " + (root.nodes[link[1]][0] + 50) + " " + root.nodes[link[1]][1]
        }).join(" ")
      }
    }
    ShapePath {
      scale: Qt.size(root.iconSize / 810, root.iconSize / 810)
      strokeColor: "transparent"
      fillColor: root.color
      fillRule: ShapePath.WindingFill
      PathSvg {
        path: root.nodes.map(function(node) {
          return "M " + (node[0] + 8) + " " + node[1] + " a 42 42 0 1 1 84 0 a 42 42 0 1 1 -84 0 Z"
        }).join(" ")
      }
    }
  }
}

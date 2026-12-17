import QtQuick
import QtQuick.Shapes

// The folded-ribbon M of the Mycelium logo, redrawn in the theme's color: the
// front ribbon solid, the ends folded behind it fainter. After mycelium_icon.png
// from threefoldtech/mycelium_flutter, copyright TFTech NV, Apache License 2.0:
// see LICENSES/Apache-2.0.txt.
Item {
  id: root

  property real iconSize: 24
  property color color: "white"

  implicitWidth: iconSize
  implicitHeight: iconSize * 675 / 1100

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      scale: Qt.size(root.iconSize / 1100, root.iconSize / 1100)
      strokeColor: "transparent"
      fillColor: Qt.rgba(root.color.r, root.color.g, root.color.b, root.color.a * 0.45)
      PathSvg { path: "M 0 440 C 6 330 60 244 147 244 C 188 244 220 262 255 288 L 418 407 C 360 468 305 515 250 558 C 170 620 92 675 37 675 C 12 675 0 660 0 636 Z M 1100 440 C 1094 330 1040 244 953 244 C 912 244 880 262 845 288 L 682 407 C 740 468 795 515 850 558 C 930 620 1008 675 1063 675 C 1088 675 1100 660 1100 636 Z" }
    }
    ShapePath {
      scale: Qt.size(root.iconSize / 1100, root.iconSize / 1100)
      strokeColor: "transparent"
      fillColor: root.color
      PathSvg { path: "M 0 440 L 0 130 C 0 42 32 0 100 0 L 248 0 C 266 0 282 8 300 22 L 550 220 L 800 22 C 818 8 834 0 852 0 L 1000 0 C 1068 0 1100 42 1100 130 L 1100 440 C 1094 330 1040 244 953 244 C 912 244 880 262 845 288 L 550 500 L 255 288 C 220 262 188 244 147 244 C 60 244 6 330 0 440 Z" }
    }
  }
}

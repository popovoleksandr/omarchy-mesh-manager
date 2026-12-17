import QtQuick
import QtQuick.Shapes

// The leaf of the Yggdrasil logo, in the theme's color. The outline is
// ic_tile_icon.xml from yggdrasil-network/yggdrasil-android, copyright 2021
// Yggdrasil Developers, MIT: see LICENSES/MIT-yggdrasil-android.txt.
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
      scale: Qt.size(root.iconSize / 480, root.iconSize / 480)
      strokeColor: "transparent"
      fillColor: root.color
      fillRule: ShapePath.WindingFill
      PathSvg { path: "m58.51,474.95c1.37,-5.62 17.69,-45.43 32.05,-78.2c14.7,-33.54 14.42,-32.23 10.32,-49.01c-5.11,-20.95 -4.8,-55.06 0.67,-73.17c19.73,-65.38 70.97,-109.69 182.24,-157.59c36.24,-15.6 56.14,-25.61 71.24,-35.83c26.61,-18.01 54.3,-49.27 63.15,-71.29c1.87,-4.65 3.96,-8.4 4.66,-8.35c2.18,0.16 1.1,66.01 -1.46,88.95c-15.82,142.09 -64.01,234.52 -143.35,274.93c-45.79,23.32 -117.97,31.97 -151.59,18.15c-4.75,-1.95 -9.76,-3.55 -11.12,-3.55c-5.12,0 -23.48,49.02 -28.75,76.76c-1.64,8.61 -4.12,20.42 -4.48,22.23c-8.2,-0.06 -0.53,-0.02 -12.19,-0.02l-12.36,0z" }
    }
  }
}

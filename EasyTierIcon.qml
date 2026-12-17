import QtQuick
import QtQuick.Shapes

// SPDX-License-Identifier: LGPL-3.0-only
// EasyTier's icon, three people on a ring around a lens, redrawn in the theme's
// color with less detail, so it reads at this size. From EasyTier/EasyTier.
Item {
  id: root

  property real iconSize: 24
  property color color: "white"

  // Head and shoulders, with the head at (x, y).
  function person(x, y) {
    return "M " + (x - 62) + " " + y + " a 62 62 0 1 1 124 0 a 62 62 0 1 1 -124 0 Z "
      + "M " + (x - 104) + " " + (y + 142) + " a 104 78 0 0 1 208 0 Z "
  }

  implicitWidth: iconSize
  implicitHeight: iconSize

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      scale: Qt.size(root.iconSize / 700, root.iconSize / 700)
      strokeColor: root.color
      strokeWidth: 42 * root.iconSize / 700
      fillColor: "transparent"
      capStyle: ShapePath.FlatCap
      PathSvg { path: "M 488 101 A 300 300 0 0 1 634 452 M 474 652 A 300 300 0 0 1 226 652 M 66 452 A 300 300 0 0 1 212 101 M 446 471 L 520 545" }
    }
    ShapePath {
      scale: Qt.size(root.iconSize / 700, root.iconSize / 700)
      strokeColor: root.color
      strokeWidth: 52 * root.iconSize / 700
      fillColor: "transparent"
      PathSvg { path: "M 240 380 a 110 110 0 1 1 220 0 a 110 110 0 1 1 -220 0 Z" }
    }
    ShapePath {
      scale: Qt.size(root.iconSize / 700, root.iconSize / 700)
      strokeColor: "transparent"
      fillColor: root.color
      fillRule: ShapePath.WindingFill
      PathSvg { path: root.person(350, 66) + root.person(108, 546) + root.person(592, 546) + "M 310 380 a 40 40 0 1 1 80 0 a 40 40 0 1 1 -80 0 Z" }
    }
  }
}

import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons

// One line of any tab: a mark or icon, a name over a hint, and a value or a button.
Item {
  id: row

  property string mark: ""
  property color markColor: Commons.Color.popups.text
  property string icon: ""
  property string title: ""
  property string hint: ""
  property string value: ""
  // Paths say most at both ends.
  property bool hintIsPath: false
  // How long the line under the row is, from 0 to 1. Below 0 there is none.
  property real share: -1
  property bool clickable: false
  default property alias trailing: extra.data

  signal clicked()

  height: Style.space(share >= 0 ? 50 : 42)

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  Rectangle {
    anchors.fill: parent
    radius: Style.cornerRadius
    color: Commons.Color.popups.text
    opacity: mouse.containsMouse && row.clickable ? 0.08 : 0
  }

  Rectangle {
    id: track
    visible: row.share >= 0
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.leftMargin: Style.spacing.sm
    anchors.rightMargin: Style.spacing.sm
    height: Style.space(2)
    radius: height / 2
    color: Qt.alpha(Commons.Color.popups.text, 0.12)

    Rectangle {
      anchors.left: parent.left
      width: Math.max(parent.height, parent.width * Math.min(1, row.share))
      height: parent.height
      radius: parent.radius
      color: Commons.Color.accent
    }
  }

  // Under the trailing button, so that one keeps its own clicks.
  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    enabled: row.clickable
    cursorShape: Qt.PointingHandCursor
    onClicked: row.clicked()
  }

  Label {
    id: markLabel
    elide: Text.ElideNone
    anchors.left: parent.left
    anchors.leftMargin: Style.spacing.sm
    anchors.verticalCenter: parent.verticalCenter
    text: row.mark
    color: row.markColor
    font.pixelSize: Style.font.heading
  }

  Image {
    id: iconImage
    visible: row.icon !== ""
    width: visible ? Style.space(24) : 0
    height: Style.space(24)
    anchors.left: markLabel.right
    anchors.verticalCenter: parent.verticalCenter
    // An icon theme can name a file that is not there.
    property string broken: ""
    source: broken !== "" && broken === row.icon ? Quickshell.iconPath("application-x-executable", true) : row.icon
    onStatusChanged: if (status === Image.Error) broken = row.icon
    sourceSize: Qt.size(48, 48)
    fillMode: Image.PreserveAspectFit
    asynchronous: true
  }

  Column {
    anchors.left: iconImage.right
    anchors.leftMargin: row.mark !== "" || row.icon !== "" ? Style.spacing.xl : 0
    anchors.right: valueLabel.left
    anchors.rightMargin: Style.spacing.lg
    anchors.verticalCenter: parent.verticalCenter

    Label { width: parent.width; text: row.title; elide: row.hintIsPath ? Text.ElideMiddle : Text.ElideRight }
    Label {
      width: parent.width
      visible: text !== ""
      text: row.hint
      elide: row.hintIsPath ? Text.ElideMiddle : Text.ElideRight
      font.pixelSize: Style.font.caption
      opacity: 0.65
    }
  }

  Label {
    id: valueLabel
    anchors.right: extra.left
    anchors.rightMargin: extra.width > 0 ? Style.spacing.lg : 0
    anchors.verticalCenter: parent.verticalCenter
    text: row.value
  }

  Row {
    id: extra
    anchors.right: parent.right
    anchors.rightMargin: Style.spacing.sm
    anchors.verticalCenter: parent.verticalCenter
  }
}

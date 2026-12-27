// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick 2.0
import Sailfish.Silica 1.0

CoverBackground {
    Column {
        anchors.centerIn: parent
        width: parent.width - Theme.paddingLarge * 2
        spacing: Theme.paddingSmall

        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "♪"
            font.pixelSize: Theme.fontSizeHuge
            color: "#fe2c55"
        }

        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Tech-Tok"
            font.pixelSize: Theme.fontSizeLarge
            color: Theme.primaryColor
        }
    }
}

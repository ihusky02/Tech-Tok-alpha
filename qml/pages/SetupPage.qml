// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick 2.0
import Sailfish.Silica 1.0
import io.thp.pyotherside 1.5

Page {
    id: page
    allowedOrientations: Orientation.All

    property string uiLang: Qt.locale().name.slice(0, 2).toLowerCase()
    property bool engineReady: false
    property string appVersion: "0.1.0"
    property string statusMsg: ""

    function t(plStr, enStr) {
        return uiLang === "pl" ? plStr : enStr
    }

    function refreshStatus() {
        py.call("techtok_backend.get_status", [], function(res) {
            if (res) {
                page.engineReady = !!res.engineReady
                page.appVersion = res.version || "0.1.0"
            }
        })
    }

    Python {
        id: py
        Component.onCompleted: {
            addImportPath("/usr/share/harbour-tech-tok/python")
            importModule("techtok_backend", function() {
                page.refreshStatus()
            })
        }
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: col.height + Theme.paddingLarge * 2

        PullDownMenu {
            MenuItem {
                text: page.t("Sprawdź ponownie", "Check again")
                onClicked: page.refreshStatus()
            }
        }

        Column {
            id: col
            width: parent.width
            spacing: Theme.paddingLarge

            PageHeader {
                title: "Tech-Tok"
                description: "v" + page.appVersion
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                wrapMode: Text.Wrap
                color: page.engineReady ? Theme.highlightColor : Theme.primaryColor
                font.pixelSize: Theme.fontSizeMedium
                text: page.engineReady
                    ? page.t(
                        "Współdzielony silnik Chromium (z Tech-Web) jest gotowy. Możesz uruchomić Tech-Tok z odizolowanym profilem logowania i natywną klawiaturą Sailfish OS.",
                        "Shared Chromium engine (from Tech-Web) is ready. You can launch Tech-Tok with an isolated login profile and native Sailfish OS keyboard."
                      )
                    : page.t(
                        "Tech-Tok współdzieli silnik Chromium zainstalowany przez Tech-Web (bez zajmowania dodatkowego miejsca). Otwórz najpierw Tech-Web i zainstaluj silnik, a potem wróć tutaj.",
                        "Tech-Tok shares the Chromium engine installed by Tech-Web (without duplicating disk space). Open Tech-Web to install the engine first, then return here."
                      )
            }

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                preferredWidth: Theme.buttonWidthLarge
                text: page.engineReady
                    ? page.t("Uruchom Tech-Tok", "Launch Tech-Tok")
                    : page.t("Otwórz Tech-Web", "Open Tech-Web")
                onClicked: {
                    if (page.engineReady) {
                        py.call("techtok_backend.launch_techtok", [""], function(res) {
                            if (res && res.ok) {
                                Qt.quit()
                            } else {
                                page.statusMsg = (res && res.error) ? String(res.error) : "Launch failed"
                            }
                        })
                    } else {
                        py.call("techtok_backend.open_techweb", [], function() {})
                    }
                }
            }

            Label {
                visible: page.statusMsg.length > 0
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                wrapMode: Text.Wrap
                color: Theme.errorColor
                font.pixelSize: Theme.fontSizeSmall
                text: page.statusMsg
            }
        }
    }
}

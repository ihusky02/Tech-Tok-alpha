// SPDX-License-Identifier: GPL-3.0-or-later
// TechTokSettingsPage.qml - Drop-in Tech-Tok settings page for Sailfish OS Settings > TechApps
import QtQuick 2.0
import Sailfish.Silica 1.0
import io.thp.pyotherside 1.5

Page {
    id: page

    allowedOrientations: Orientation.All
    property string uiLang: Qt.locale().name.slice(0, 2).toLowerCase()
    property string statusNote: ""
    property var cfg: ({
        "version": "0.1.0",
        "startPage": "foryou",
        "startMuted": false,
        "updateChannel": "stable",
        "profileSizeMb": 0
    })

    function t(plStr, enStr) {
        return uiLang === "pl" ? plStr : enStr
    }

    function syncControls() {
        var sp = cfg.startPage || "foryou"
        startCombo.currentIndex = (sp === "following") ? 1 : (sp === "explore" ? 2 : 0)
        mutedSwitch.checked = !!cfg.startMuted
        chCombo.currentIndex = cfg.updateChannel === "alpha" ? 1 : 0
    }

    function savePatch(patch) {
        py.call("techtok_settings_helper.save_settings", [patch], function(res) {
            if (res) {
                page.cfg = res
                page.syncControls()
            }
        })
    }

    Python {
        id: py
        Component.onCompleted: {
            addImportPath("/usr/share/techapps-settings/apps.d")
            importModule("techtok_settings_helper", function() {
                py.call("techtok_settings_helper.get_settings", [], function(res) {
                    if (res) {
                        page.cfg = res
                        page.syncControls()
                    }
                })
            })
        }
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: col.height + Theme.paddingLarge * 2

        Column {
            id: col
            width: parent.width
            spacing: Theme.paddingSmall

            PageHeader {
                title: "Tech-Tok"
                description: "v" + cfg.version
            }

            SectionHeader {
                text: page.t("Odtwarzanie i start", "Playback & Startup")
            }

            ComboBox {
                id: startCombo
                label: page.t("Strona startowa", "Start page")
                menu: ContextMenu {
                    MenuItem { text: page.t("Dla Ciebie", "For You"); onClicked: page.savePatch({ "startPage": "foryou" }) }
                    MenuItem { text: page.t("Obserwowani", "Following"); onClicked: page.savePatch({ "startPage": "following" }) }
                    MenuItem { text: page.t("Eksploruj", "Explore"); onClicked: page.savePatch({ "startPage": "explore" }) }
                }
            }

            TextSwitch {
                id: mutedSwitch
                text: page.t("Uruchamiaj wyciszony", "Start muted")
                description: page.t("Wycisza dźwięk wideo przy starcie aplikacji.", "Mutes video audio on app startup.")
                onClicked: page.savePatch({ "startMuted": checked })
            }

            SectionHeader {
                text: page.t("Aktualizacje", "Updates")
            }

            ComboBox {
                id: chCombo
                label: page.t("Kanał aktualizacji", "Update Channel")
                menu: ContextMenu {
                    MenuItem { text: "Stable"; onClicked: page.savePatch({ "updateChannel": "stable" }) }
                    MenuItem { text: "Alpha";  onClicked: page.savePatch({ "updateChannel": "alpha" }) }
                }
            }

            SectionHeader {
                text: page.t("Dane i sesja", "Data & Session")
            }

            DetailItem {
                label: page.t("Rozmiar profilu", "Profile size")
                value: cfg.profileSizeMb + " MB"
            }

            ButtonLayout {
                Button {
                    text: page.t("Wyczyść cache", "Clear cache")
                    onClicked: {
                        py.call("techtok_settings_helper.clear_cache", [], function(res) {
                            if (res && res.settings) {
                                page.cfg = res.settings
                                page.statusNote = page.t("Wyczyszczono pamięć podręczną (sesja zachowana).", "Cache cleared (login session preserved).")
                            }
                        })
                    }
                }

                Button {
                    text: page.t("Wyloguj i wyczyść profil", "Sign out & reset profile")
                    onClicked: {
                        py.call("techtok_settings_helper.reset_profile", [], function(res) {
                            if (res && res.settings) {
                                page.cfg = res.settings
                                page.statusNote = page.t("Zresetowano profil Tech-Tok.", "Tech-Tok profile reset.")
                            }
                        })
                    }
                }
            }

            Label {
                visible: page.statusNote.length > 0
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                wrapMode: Text.Wrap
                color: Theme.highlightColor
                font.pixelSize: Theme.fontSizeSmall
                text: page.statusNote
            }
        }

        VerticalScrollDecorator {}
    }
}

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

BarWidget {
  id: root
  moduleName: "shivam.dual-stereo"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string scriptPath: {
    var url = String(Qt.resolvedUrl("dual-stereo-ctl.sh"))
    return url.indexOf("file://") === 0 ? url.substring(7) : url
  }

  // State (avoid reserved Item property names like state/enabled/visible)
  property bool popupOpen: false
  property bool busy: false
  property bool testing: false
  property bool stereoActive: false
  property string leftSink: ""
  property string rightSink: ""
  property bool leftConnected: false
  property bool rightConnected: false
  property int leftVol: 0
  property int rightVol: 0
  property int masterVol: 100
  property bool monoPerSpeaker: true
  property string delayTarget: "none"
  property int delayMs: 0
  property var sinks: []
  property string errorMessage: ""

  readonly property var leftSinkInfo: Model.findSink(sinks, leftSink)
  readonly property var rightSinkInfo: Model.findSink(sinks, rightSink)
  readonly property int bluetoothCount: {
    var n = 0
    for (var i = 0; i < sinks.length; i++) {
      if (sinks[i].isBluetooth) n++
    }
    return n
  }
  readonly property string barIconGlyph: {
    if (stereoActive) return "\u{F0D38}"     // md-speaker_multiple
    if (leftConnected && rightConnected) return "\u{F09A2}" // md-speaker_bluetooth
    return "\u{F04C4}"                        // md-speaker_off
  }
  readonly property string summaryText: Model.statusSummary(
    stereoActive,
    leftConnected,
    rightConnected,
    sinks.length,
    function(k) { return strings.t(k) }
  )
  readonly property string barTooltipText: {
    var leftLbl = Model.sanitizePlainText(Model.sinkLabel(leftSinkInfo) || strings.t("speaker.notSet"))
    var rightLbl = Model.sanitizePlainText(Model.sinkLabel(rightSinkInfo) || strings.t("speaker.notSet"))
    if (stereoActive) {
      return strings.t("tooltip.active").arg(leftLbl).arg(rightLbl)
    }
    if (leftConnected && rightConnected) {
      return strings.t("tooltip.ready").arg(leftLbl + " / " + rightLbl)
    }
    return strings.t("tooltip.unavailable")
  }

  readonly property color popupText: Commons.Color.popups.text
  readonly property color mutedText: Qt.darker(popupText, 1.35)
  readonly property color cardBg: Qt.rgba(popupText.r, popupText.g, popupText.b, 0.06)
  readonly property color activeBg: Style.selectedFillFor(popupText, Commons.Color.accent)
  readonly property color dividerColor: Qt.rgba(popupText.r, popupText.g, popupText.b, 0.14)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function close() {
    popupOpen = false
  }

  function applyStatus(rawText) {
    var text = String(rawText || "").trim()
    if (!text) return
    try {
      var data = JSON.parse(text)
      stereoActive = !!data.active
      leftSink = String(data.leftSink || "")
      rightSink = String(data.rightSink || "")
      leftConnected = !!data.leftConnected
      rightConnected = !!data.rightConnected
      leftVol = Model.clampInt(data.leftVol, 0, 150)
      rightVol = Model.clampInt(data.rightVol, 0, 150)
      masterVol = Model.clampInt(data.masterVol, 0, 150)
      monoPerSpeaker = data.monoPerSpeaker !== undefined ? !!data.monoPerSpeaker : true
      delayTarget = String(data.delayTarget || "none")
      delayMs = Model.clampInt(data.delayMs, 0, 300)
      sinks = Array.isArray(data.sinks) ? data.sinks : []
      errorMessage = String(data.error || "")
    } catch (e) {
      errorMessage = "Failed to parse audio status"
    }
  }

  function runCtl(args, markBusy) {
    if (ctlProcess.running) return
    if (markBusy) busy = true
    errorMessage = ""
    ctlProcess.command = [scriptPath].concat(args)
    ctlProcess.running = true
  }

  function refresh() {
    runCtl(["status"], false)
  }

  function toggleStereo() {
    runCtl(["toggle"], true)
  }

  function swapSpeakers() {
    runCtl(["swap"], true)
  }

  function playTest(side) {
    if (testProcess.running) return
    testing = true
    testProcess.command = [scriptPath, "test", side]
    testProcess.running = true
  }

  Component.onCompleted: refresh()

  Process {
    id: ctlProcess
    stdout: StdioCollector { id: ctlStdout }
    stderr: StdioCollector { id: ctlStderr }
    onExited: function(exitCode) {
      root.busy = false
      var out = String(ctlStdout.text || "").trim()
      if (out) {
        root.applyStatus(out)
      }
      if (exitCode !== 0 && !root.errorMessage) {
        var err = String(ctlStderr.text || "").trim()
        root.errorMessage = err || "Audio routing command failed"
      }
    }
  }

  Process {
    id: testProcess
    onExited: function() {
      root.testing = false
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barIconGlyph
    active: root.stereoActive
    tooltipText: root.barTooltipText
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.toggleStereo()
      } else {
        root.popupOpen = !root.popupOpen
        if (root.popupOpen) root.refresh()
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(356))
    contentHeight: popup.fittedContentHeight(mainColumn.implicitHeight)

    Column {
      id: mainColumn
      width: parent.width
      spacing: Style.space(10)

      // Header row
      RowLayout {
        width: parent.width
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          text: root.barIconGlyph
          color: root.stereoActive ? Commons.Color.accent : root.popupText
          font.family: Style.font.family
          font.pixelSize: Style.font.icon + 4
        }

        Column {
          Layout.fillWidth: true
          spacing: 1

          Text {
            textFormat: Text.PlainText
            text: strings.t("title")
            color: root.popupText
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
            elide: Text.ElideRight
            width: parent.width
          }

          Text {
            textFormat: Text.PlainText
            text: root.summaryText
            color: root.stereoActive ? Commons.Color.accent : root.mutedText
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            width: parent.width
          }
        }

        PanelActionButton {
          iconText: "\u{F0450}" // md-refresh
          tooltipText: strings.t("action.refresh")
          foreground: root.popupText
          onClicked: root.refresh()
        }

        ToggleSwitch {
          checked: root.stereoActive
          busy: root.busy
          interactive: root.stereoActive || (root.leftConnected && root.rightConnected)
          foreground: root.popupText
          accent: Commons.Color.accent
          onToggled: root.toggleStereo()
        }
      }

      // Error banner
      Rectangle {
        visible: root.errorMessage !== ""
        width: parent.width
        radius: Math.min(Style.cornerRadius, Style.space(6))
        color: Qt.rgba(0.9, 0.25, 0.25, 0.16)
        border.width: 1
        border.color: Qt.rgba(0.9, 0.25, 0.25, 0.45)
        implicitHeight: errText.implicitHeight + Style.space(10)

        Text {
          id: errText
          anchors.fill: parent
          anchors.margins: Style.space(6)
          textFormat: Text.PlainText
          text: root.errorMessage
          color: root.popupText
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          wrapMode: Text.Wrap
        }
      }

      PanelSeparator { width: parent.width; foreground: root.popupText }

      // Side-by-side Left / Swap / Right speaker stage
      RowLayout {
        width: parent.width
        spacing: Style.space(6)

        // Left Speaker Card
        Rectangle {
          Layout.fillWidth: true
          Layout.preferredWidth: 100
          radius: Math.min(Style.cornerRadius, Style.space(8))
          color: root.stereoActive && root.leftConnected ? root.activeBg : root.cardBg
          border.width: 1
          border.color: root.stereoActive && root.leftConnected
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.55)
            : root.dividerColor
          implicitHeight: leftCol.implicitHeight + Style.space(16)

          Column {
            id: leftCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Style.space(8)
            spacing: Style.space(5)

            RowLayout {
              width: parent.width
              spacing: Style.space(4)

              Rectangle {
                radius: Math.min(Style.cornerRadius, Style.space(4))
                color: root.stereoActive ? Commons.Color.accent : Qt.darker(root.popupText, 2.2)
                implicitWidth: leftBadge.implicitWidth + Style.space(8)
                implicitHeight: leftBadge.implicitHeight + Style.space(2)

                Text {
                  id: leftBadge
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: strings.t("channel.left")
                  color: Commons.Color.background
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 2)
                  font.bold: true
                }
              }

              Item { Layout.fillWidth: true }

              Text {
                textFormat: Text.PlainText
                text: strings.t("speaker.volumeValue").arg(Commons.I18n.formatNumber(root.leftVol))
                color: root.mutedText
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.leftSinkInfo ? (root.leftSinkInfo.description || root.leftSinkInfo.name) : strings.t("speaker.notSet")
              color: root.popupText
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: true
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.leftConnected
                ? (root.leftSinkInfo && root.leftSinkInfo.shortAddr ? root.leftSinkInfo.shortAddr : "Audio")
                : strings.t("speaker.disconnected")
              color: root.leftConnected ? root.mutedText : Qt.rgba(0.95, 0.4, 0.4, 0.9)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }

            PanelSlider {
              width: parent.width
              bar: root.bar
              minimum: 0
              maximum: 100
              step: 2
              integer: true
              value: Math.min(100, root.leftVol)
              fillColor: root.stereoActive ? Commons.Color.accent : root.popupText
              knobColor: root.popupText
              onMoved: function(v) { root.leftVol = Math.round(v) }
              onReleased: function(v) { root.runCtl(["set-volume", "left", String(Math.round(v))], false) }
            }

            Button {
              width: parent.width
              text: strings.t("action.testLeft")
              iconText: "\u{F040A}" // md-play
              bordered: true
              foreground: root.popupText
              accent: Commons.Color.accent
              fontSize: Style.font.caption
              iconSize: Style.font.caption + 2
              verticalPadding: Style.space(4)
              horizontalPadding: Style.space(6)
              onClicked: root.playTest("left")
            }
          }
        }

        // Center Swap L/R Button
        PanelActionButton {
          Layout.alignment: Qt.AlignVCenter
          iconText: "\u{F04E1}" // md-swap_horizontal
          tooltipText: strings.t("action.swap")
          foreground: root.popupText
          outlined: true
          onClicked: root.swapSpeakers()
        }

        // Right Speaker Card
        Rectangle {
          Layout.fillWidth: true
          Layout.preferredWidth: 100
          radius: Math.min(Style.cornerRadius, Style.space(8))
          color: root.stereoActive && root.rightConnected ? root.activeBg : root.cardBg
          border.width: 1
          border.color: root.stereoActive && root.rightConnected
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.55)
            : root.dividerColor
          implicitHeight: rightCol.implicitHeight + Style.space(16)

          Column {
            id: rightCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Style.space(8)
            spacing: Style.space(5)

            RowLayout {
              width: parent.width
              spacing: Style.space(4)

              Rectangle {
                radius: Math.min(Style.cornerRadius, Style.space(4))
                color: root.stereoActive ? Commons.Color.accent : Qt.darker(root.popupText, 2.2)
                implicitWidth: rightBadge.implicitWidth + Style.space(8)
                implicitHeight: rightBadge.implicitHeight + Style.space(2)

                Text {
                  id: rightBadge
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: strings.t("channel.right")
                  color: Commons.Color.background
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 2)
                  font.bold: true
                }
              }

              Item { Layout.fillWidth: true }

              Text {
                textFormat: Text.PlainText
                text: strings.t("speaker.volumeValue").arg(Commons.I18n.formatNumber(root.rightVol))
                color: root.mutedText
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.rightSinkInfo ? (root.rightSinkInfo.description || root.rightSinkInfo.name) : strings.t("speaker.notSet")
              color: root.popupText
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: true
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.rightConnected
                ? (root.rightSinkInfo && root.rightSinkInfo.shortAddr ? root.rightSinkInfo.shortAddr : "Audio")
                : strings.t("speaker.disconnected")
              color: root.rightConnected ? root.mutedText : Qt.rgba(0.95, 0.4, 0.4, 0.9)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }

            PanelSlider {
              width: parent.width
              bar: root.bar
              minimum: 0
              maximum: 100
              step: 2
              integer: true
              value: Math.min(100, root.rightVol)
              fillColor: root.stereoActive ? Commons.Color.accent : root.popupText
              knobColor: root.popupText
              onMoved: function(v) { root.rightVol = Math.round(v) }
              onReleased: function(v) { root.runCtl(["set-volume", "right", String(Math.round(v))], false) }
            }

            Button {
              width: parent.width
              text: strings.t("action.testRight")
              iconText: "\u{F040A}" // md-play
              bordered: true
              foreground: root.popupText
              accent: Commons.Color.accent
              fontSize: Style.font.caption
              iconSize: Style.font.caption + 2
              verticalPadding: Style.space(4)
              horizontalPadding: Style.space(6)
              onClicked: root.playTest("right")
            }
          }
        }
      }

      // Test both L -> R button
      Button {
        width: parent.width
        text: strings.t("action.testBoth")
        iconText: "\u{F040A}" // md-play
        bordered: true
        selected: root.testing
        foreground: root.popupText
        accent: Commons.Color.accent
        fontSize: Style.font.body
        verticalPadding: Style.space(5)
        onClicked: root.playTest("both")
      }

      // Master Volume (active only)
      Column {
        visible: root.stereoActive
        width: parent.width
        spacing: Style.space(4)

        RowLayout {
          width: parent.width
          PanelSectionHeader {
            text: strings.t("section.master")
            foreground: root.popupText
          }
          Item { Layout.fillWidth: true }
          Text {
            textFormat: Text.PlainText
            text: strings.t("speaker.volumeValue").arg(Commons.I18n.formatNumber(root.masterVol))
            color: root.mutedText
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }

        PanelSlider {
          width: parent.width
          bar: root.bar
          minimum: 0
          maximum: 100
          step: 2
          integer: true
          value: Math.min(100, root.masterVol)
          fillColor: Commons.Color.accent
          knobColor: root.popupText
          onMoved: function(v) { root.masterVol = Math.round(v) }
          onReleased: function(v) { root.runCtl(["set-volume", "master", String(Math.round(v))], false) }
        }
      }

      PanelSeparator { width: parent.width; foreground: root.popupText }

      // Mono-per-speaker option
      RowLayout {
        width: parent.width
        spacing: Style.space(8)

        Column {
          Layout.fillWidth: true
          spacing: 1

          Text {
            textFormat: Text.PlainText
            text: strings.t("option.monoPerSpeaker")
            color: root.popupText
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
            width: parent.width
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t("option.monoPerSpeakerHint")
            color: root.mutedText
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
            width: parent.width
          }
        }

        ToggleSwitch {
          checked: root.monoPerSpeaker
          foreground: root.popupText
          accent: Commons.Color.accent
          onToggled: root.runCtl(["set-mono", root.monoPerSpeaker ? "false" : "true"], true)
        }
      }

      // Wireless sync delay
      Column {
        width: parent.width
        spacing: Style.space(5)

        RowLayout {
          width: parent.width
          PanelSectionHeader {
            text: strings.t("section.delay")
            foreground: root.popupText
          }
          Item { Layout.fillWidth: true }
          Text {
            visible: root.delayTarget !== "none"
            textFormat: Text.PlainText
            text: strings.t("delay.value").arg(Commons.I18n.formatNumber(root.delayMs))
            color: root.mutedText
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }

        RowLayout {
          width: parent.width
          spacing: Style.space(4)

          Repeater {
            model: [
              { value: "none", label: strings.t("delay.none") },
              { value: "left", label: strings.t("delay.left") },
              { value: "right", label: strings.t("delay.right") }
            ]

            delegate: Button {
              Layout.fillWidth: true
              text: modelData.label
              selected: root.delayTarget === modelData.value
              bordered: true
              foreground: root.popupText
              accent: Commons.Color.accent
              fontSize: Style.font.caption
              verticalPadding: Style.space(4)
              horizontalPadding: Style.space(6)
              onClicked: {
                var nextMs = modelData.value === "none" ? 0 : (root.delayMs > 0 ? root.delayMs : 40)
                root.delayTarget = modelData.value
                root.delayMs = nextMs
                root.runCtl(["set-delay", modelData.value, String(nextMs)], true)
              }
            }
          }
        }

        PanelSlider {
          visible: root.delayTarget !== "none"
          width: parent.width
          bar: root.bar
          minimum: 0
          maximum: 250
          step: 5
          integer: true
          value: root.delayMs
          fillColor: Commons.Color.accent
          knobColor: root.popupText
          onMoved: function(v) { root.delayMs = Math.round(v) }
          onReleased: function(v) {
            root.runCtl(["set-delay", root.delayTarget, String(Math.round(v))], true)
          }
        }

        Text {
          visible: root.delayTarget !== "none"
          width: parent.width
          textFormat: Text.PlainText
          text: strings.t("delay.hint")
          color: root.mutedText
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          wrapMode: Text.Wrap
        }
      }

      PanelSeparator { width: parent.width; foreground: root.popupText }

      // Assign speakers list
      Column {
        width: parent.width
        spacing: Style.space(4)

        PanelSectionHeader {
          text: strings.t("section.assign")
          foreground: root.popupText
        }

        Text {
          visible: root.sinks.length === 0
          width: parent.width
          textFormat: Text.PlainText
          text: strings.t("assign.empty")
          color: root.mutedText
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          wrapMode: Text.Wrap
        }

        Repeater {
          model: root.sinks

          delegate: RowLayout {
            width: parent.width
            spacing: Style.space(6)

            Text {
              textFormat: Text.PlainText
              text: modelData.isBluetooth ? "\u{F09A2}" : "\u{F04C3}"
              color: (modelData.name === root.leftSink || modelData.name === root.rightSink)
                ? Commons.Color.accent
                : root.mutedText
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: Model.sinkLabel(modelData)
              color: root.popupText
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }

            Button {
              text: strings.t("channel.leftShort")
              selected: modelData.name === root.leftSink
              bordered: true
              foreground: root.popupText
              accent: Commons.Color.accent
              fontSize: Style.font.caption
              verticalPadding: Style.space(2)
              horizontalPadding: Style.space(7)
              onClicked: root.runCtl(["set-left", modelData.name], true)
            }

            Button {
              text: strings.t("channel.rightShort")
              selected: modelData.name === root.rightSink
              bordered: true
              foreground: root.popupText
              accent: Commons.Color.accent
              fontSize: Style.font.caption
              verticalPadding: Style.space(2)
              horizontalPadding: Style.space(7)
              onClicked: root.runCtl(["set-right", modelData.name], true)
            }
          }
        }
      }
    }
  }
}

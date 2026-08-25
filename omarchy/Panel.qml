import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Native Quattro popup for Coolify deployments: current and recent
// deployments in one column per server. State flows in from BarWidget.qml
// (fed by the Rust watch stream).
Panel {
  id: root
  moduleName: "luca.coolify"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root
  readonly property var watcher: hostWidget || root
  readonly property bool hasWatcher: watcher !== null && watcher !== root

  readonly property color foreground: bar ? bar.foreground : Color.foreground
  readonly property color urgent: bar ? bar.urgent : Color.urgent
  readonly property color active: Color.bar.active
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property color accent: Color.accent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // Per-server column width. Long commit messages wrap/elide inside it.
  readonly property int serverColumnWidth: Style.space(320)

  readonly property var status: hasWatcher ? (watcher.status || null) : null
  readonly property bool isError: status !== null && status.state === "error"
  readonly property var servers: status !== null && status.state === "ok"
    ? status.servers : []

  // Lightweight cursor model: mouse hover paints one CursorSurface at a
  // time. Keyboard ↑/↓ still scroll the flickable; Enter opens the row.
  property bool cursorActive: false
  property string cursorId: ""
  property string cursorUrl: ""

  function openUrl(url) {
    if (!hasWatcher || typeof watcher.openUrl !== "function") return
    watcher.openUrl(url)
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function setCursor(id, url) {
    root.cursorActive = true
    root.cursorId = String(id || "")
    root.cursorUrl = String(url || "")
  }

  function activateCursor() {
    if (root.cursorUrl !== "") root.openUrl(root.cursorUrl)
  }

  function statusColor(status) {
    if (Model.isActive(status)) return root.active
    if (String(status || "") === "failed") return root.urgent
    return root.dim
  }

  function serverCursorId(serverIndex) {
    return "server:" + serverIndex
  }

  function deploymentCursorId(serverIndex, appIndex, depIndex) {
    return "dep:" + serverIndex + ":" + appIndex + ":" + depIndex
  }

  onOpenedChanged: if (opened) {
    root.cursorActive = false
    root.cursorId = ""
    root.cursorUrl = ""
    if (panelFlick) panelFlick.contentY = 0
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    // Grow with the number of servers (clamped to the screen by
    // fittedContentWidth), so one column fits without eliding.
    contentWidth: panel.fittedContentWidth(
      Math.max(Style.space(360), serversRow.implicitWidth))
    contentHeight: panel.fittedContentHeight(
      column.implicitHeight, Style.space(560))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onActivateRequested: root.activateCursor()
      onMoveRequested: function(dx, dy) {
        if (dy === 0) return
        panelFlick.contentY = Math.max(0, Math.min(
          panelFlick.contentY + dy * Style.space(44),
          Math.max(0, panelFlick.contentHeight - panelFlick.height)))
      }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: column.implicitWidth
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalAndVerticalFlick
        interactive: contentHeight > height || contentWidth > width
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
        ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: Math.max(panelFlick.width, panelFlick.contentWidth)
          spacing: Style.spacing.panelGap

          PanelHero {
            width: parent.width
            title: "Coolify"
            meta: Model.metaLine(root.status)
            // Short pill — long copy used to inflate the hero and fight
            // the title. Errors still surface below the hero.
            detail: Model.stripMarkup(Model.heroDetail(root.status))
            foreground: root.foreground
            fontFamily: root.fontFamily

            iconComponent: Component {
              Text {
                // nf-md-rocket-launch — matches Quattro's Nerd Font icons
                // instead of the bar's emoji glyph.
                text: "󰓅"
                textFormat: Text.PlainText
                color: root.isError ? root.urgent : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
              }
            }
          }

          Text {
            width: parent.width
            visible: root.isError
            text: Model.stripMarkup(root.status && root.status.error
              ? root.status.error : "Config error")
            textFormat: Text.PlainText
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            wrapMode: Text.WordWrap
          }

          Text {
            width: parent.width
            visible: root.isError
            text: "Create ~/.config/coolify-qs/config.json with your servers and tokens."
            textFormat: Text.PlainText
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          Text {
            width: parent.width
            visible: root.status !== null && !root.isError && root.servers.length === 0
            text: "No servers configured."
            textFormat: Text.PlainText
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
          }

          Row {
            id: serversRow
            spacing: Style.space(18)
            visible: root.servers.length > 0

            Repeater {
              model: root.servers
              delegate: serverColumnDelegate
            }
          }
        }
      }
    }
  }

  Component {
    id: serverColumnDelegate
    Column {
      id: serverColumn
      width: root.serverColumnWidth
      spacing: Style.spacing.rowGap

      required property var modelData
      required property int index
      readonly property int serverIndex: index

      readonly property var shownApps: Model.appsWithDeployments(modelData.apps)
      readonly property int hiddenAppCount: (modelData.apps || []).length - shownApps.length
      readonly property string hostId: root.serverCursorId(serverIndex)
      readonly property bool online: modelData.online === true

      // ---- Server header -------------------------------------------------
      RowLayout {
        width: parent.width
        spacing: Style.space(8)

        // Online / offline pulse.
        Rectangle {
          Layout.alignment: Qt.AlignVCenter
          width: Style.space(8)
          height: Style.space(8)
          radius: width / 2
          color: serverColumn.online ? root.active : root.urgent
          opacity: serverColumn.online ? 0.9 : 0.75
        }

        PanelSectionHeader {
          Layout.fillWidth: true
          foreground: root.foreground
          fontFamily: root.fontFamily
          text: Model.stripMarkup((serverColumn.online ? "" : "\u2298 ")
            + (modelData.name || "server")
            + (serverColumn.online ? "" : " \u2014 offline"))
          elide: Text.ElideRight
          wrapMode: Text.NoWrap
        }
      }

      CursorSurface {
        id: hostRow
        width: parent.width
        implicitHeight: hostContent.implicitHeight + Style.spacing.md * 2
        foreground: root.foreground
        accent: root.accent
        hasCursor: root.cursorActive && root.cursorId === serverColumn.hostId

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: root.setCursor(serverColumn.hostId, modelData.url)
          onClicked: root.openUrl(modelData.url)
        }

        RowLayout {
          id: hostContent
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(8)
          spacing: Style.space(8)

          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.space(1)

            Text {
              Layout.fillWidth: true
              text: Model.hostLabel(modelData.url)
              textFormat: Text.PlainText
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              elide: Text.ElideRight
              wrapMode: Text.NoWrap
            }

            Text {
              Layout.fillWidth: true
              visible: serverColumn.online
              text: {
                var activity = Model.serverActivity(modelData)
                return activity !== "" ? activity : "Open in Coolify"
              }
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
              wrapMode: Text.NoWrap
            }
          }

          Text {
            text: "󰏌"
            textFormat: Text.PlainText
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.icon
            Layout.alignment: Qt.AlignVCenter
          }
        }
      }

      Text {
        width: parent.width
        visible: !serverColumn.online && !!modelData.error
        text: modelData.error || ""
        textFormat: Text.PlainText
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      // ---- Applications --------------------------------------------------
      Repeater {
        model: serverColumn.shownApps
        delegate: appDelegate
      }

      Text {
        width: parent.width
        visible: serverColumn.hiddenAppCount > 0
        text: serverColumn.hiddenAppCount === 1
          ? "1 app without deployments"
          : serverColumn.hiddenAppCount + " apps without deployments"
        textFormat: Text.PlainText
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      Text {
        width: parent.width
        visible: serverColumn.online && serverColumn.shownApps.length === 0
          && serverColumn.hiddenAppCount === 0
        text: "No recent deployments"
        textFormat: Text.PlainText
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }
  }

  Component {
    id: appDelegate
    Column {
      id: appColumn
      width: root.serverColumnWidth
      spacing: Style.spacing.md
      topPadding: Style.space(4)

      required property var modelData
      required property int index
      readonly property int appIndex: index
      readonly property int serverIndex: parent && typeof parent.serverIndex === "number"
        ? parent.serverIndex : 0

      PanelSeparator {
        width: parent.width
        foreground: root.foreground
      }

      Column {
        width: parent.width
        spacing: Style.space(1)

        Text {
          width: parent.width
          text: Model.stripMarkup(modelData.name || modelData.uuid || "application")
          textFormat: Text.PlainText
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          elide: Text.ElideRight
          wrapMode: Text.NoWrap
        }

        Text {
          width: parent.width
          visible: !!modelData.fqdn
          text: Model.stripMarkup(modelData.fqdn || "")
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          wrapMode: Text.NoWrap
        }
      }

      Text {
        width: parent.width
        visible: !(modelData.deployments && modelData.deployments.length > 0)
          && !!modelData.error
        text: Model.shortName(modelData.error || "", 200)
        textFormat: Text.PlainText
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      Column {
        id: deploymentsColumn
        width: parent.width
        spacing: Style.space(4)
        readonly property int serverIndex: appColumn.serverIndex
        readonly property int appIndex: appColumn.appIndex

        Repeater {
          model: modelData.deployments || []
          delegate: deploymentDelegate
        }
      }
    }
  }

  Component {
    id: deploymentDelegate
    CursorSurface {
      id: depRow
      width: root.serverColumnWidth
      implicitHeight: depContent.implicitHeight + Style.spacing.md * 2
      foreground: root.foreground
      accent: root.accent
      // Soft selected fill for the live deployment so the eye lands on
      // what's happening without needing the cursor.
      current: Model.isActive(modelData.status)
      hasCursor: root.cursorActive && root.cursorId === depRow.rowId

      required property var modelData
      required property int index

      readonly property int serverIndex: parent && typeof parent.serverIndex === "number"
        ? parent.serverIndex : 0
      readonly property int appIndex: parent && typeof parent.appIndex === "number"
        ? parent.appIndex : 0
      readonly property string rowId: root.deploymentCursorId(
        serverIndex, appIndex, index)
      readonly property string rowUrl: modelData.deploymentUrl || ""
      readonly property color tone: root.statusColor(modelData.status)
      readonly property bool clickable: rowUrl !== ""

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        enabled: depRow.clickable
        cursorShape: depRow.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onEntered: root.setCursor(depRow.rowId, depRow.rowUrl)
        onClicked: if (depRow.clickable) root.openUrl(depRow.rowUrl)
      }

      RowLayout {
        id: depContent
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Style.space(8)
        anchors.rightMargin: Style.space(10)
        spacing: Style.space(10)

        // Status accent rail — reads faster than a lone glyph in a dense list.
        Rectangle {
          Layout.alignment: Qt.AlignVCenter
          width: Style.space(3)
          height: Math.max(Style.space(28), depLabels.implicitHeight)
          radius: width / 2
          color: depRow.tone
          opacity: Model.isActive(modelData.status) ? 1.0 : 0.7
        }

        ColumnLayout {
          id: depLabels
          Layout.fillWidth: true
          spacing: Style.space(1)

          Text {
            Layout.fillWidth: true
            text: Model.stripMarkup(Model.deploymentTitle(modelData))
            textFormat: Text.PlainText
            color: Model.isActive(modelData.status) ? root.foreground : root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            font.bold: Model.isActive(modelData.status)
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
          }

          Text {
            Layout.fillWidth: true
            visible: Model.deploymentMeta(modelData) !== ""
            text: Model.stripMarkup(Model.deploymentMeta(modelData))
            textFormat: Text.PlainText
            color: depRow.tone
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
          }
        }
      }
    }
  }
}

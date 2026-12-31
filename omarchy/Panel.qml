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
  readonly property color accent: Color.accent
  readonly property color warning: Color.warning
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // Per-server column width. Long commit messages wrap inside it.
  readonly property int serverColumnWidth: Style.space(320)

  readonly property var status: hasWatcher ? (watcher.status || null) : null
  readonly property bool isError: status !== null && status.state === "error"
  readonly property var servers: status !== null && status.state === "ok"
    ? status.servers : []

  // One cursor model shared by mouse hover and keyboard arrows. Exactly one
  // row is highlighted at a time; ids match Model.navigableRows so arrow keys
  // can move between columns and rows without a second index registry.
  property bool cursorActive: false
  property bool cursorByMouse: false
  property int cursorServer: 0
  property int cursorRow: 0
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

  function hostCursorId(url) {
    return "server:" + String(url || "")
  }

  function deploymentCursorId(url) {
    return "dep:" + String(url || "")
  }

  function serverRows(serverIndex) {
    return Model.navigableRows(root.servers[serverIndex])
  }

  function focusCursor(id, fallbackUrl, viaMouse) {
    var wanted = String(id || "")
    for (var s = 0; s < root.servers.length; s++) {
      var rows = root.serverRows(s)
      for (var r = 0; r < rows.length; r++) {
        if (String(rows[r].id || "") !== wanted) continue
        root.cursorActive = true
        root.cursorByMouse = viaMouse === true
        root.cursorServer = s
        root.cursorRow = r
        root.cursorId = wanted
        root.cursorUrl = String(rows[r].url || fallbackUrl || "")
        return true
      }
    }
    return false
  }

  function setCursorAt(serverIndex, rowIndex, viaMouse) {
    var rows = root.serverRows(serverIndex)
    if (rows.length === 0) return false
    var clampedRow = Math.max(0, Math.min(rowIndex, rows.length - 1))
    var row = rows[clampedRow]
    root.cursorActive = true
    root.cursorByMouse = viaMouse === true
    root.cursorServer = serverIndex
    root.cursorRow = clampedRow
    root.cursorId = String(row.id || "")
    root.cursorUrl = String(row.url || "")
    return true
  }

  function clearCursor() {
    root.cursorActive = false
    root.cursorByMouse = false
    root.cursorId = ""
    root.cursorUrl = ""
  }

  function hoverRow(id, url) {
    root.focusCursor(id, url, true)
  }

  function leaveRow(id) {
    if (root.cursorActive && root.cursorByMouse && root.cursorId === id)
      root.clearCursor()
  }

  function moveCursor(dx, dy) {
    if (root.servers.length === 0) return
    if (!root.cursorActive) {
      for (var s = 0; s < root.servers.length; s++)
        if (root.setCursorAt(s, 0, false)) return
      return
    }
    if (dx !== 0) {
      var nextServer = Math.max(0, Math.min(
        root.cursorServer + dx, root.servers.length - 1))
      root.setCursorAt(nextServer, root.cursorRow, false)
      return
    }
    if (dy !== 0)
      root.setCursorAt(root.cursorServer, root.cursorRow + dy, false)
  }

  function activateCursor() {
    if (root.cursorActive && root.cursorUrl !== "") root.openUrl(root.cursorUrl)
  }

  function syncCursor() {
    if (!root.cursorActive) return
    if (!root.focusCursor(root.cursorId, root.cursorUrl, root.cursorByMouse))
      root.clearCursor()
  }

  // Keep the keyboard cursor's row inside the scroll viewport, both across
  // server columns and down a long deployment list.
  function revealRow(item) {
    if (!item || !panelFlick) return
    var pos = item.mapToItem(column, 0, 0)
    var inset = Style.spacing.lg
    var maxY = Math.max(0, panelFlick.contentHeight - panelFlick.height)
    if (pos.y < panelFlick.contentY + inset)
      panelFlick.contentY = Math.max(0, Math.min(pos.y - inset, maxY))
    else if (pos.y + item.height > panelFlick.contentY + panelFlick.height - inset)
      panelFlick.contentY = Math.max(0, Math.min(
        pos.y + item.height - panelFlick.height + inset, maxY))
    var maxX = Math.max(0, panelFlick.contentWidth - panelFlick.width)
    if (pos.x < panelFlick.contentX + inset)
      panelFlick.contentX = Math.max(0, Math.min(pos.x - inset, maxX))
    else if (pos.x + item.width > panelFlick.contentX + panelFlick.width - inset)
      panelFlick.contentX = Math.max(0, Math.min(
        pos.x + item.width - panelFlick.width + inset, maxX))
  }

  function statusColor(status) {
    var s = String(status || "")
    if (s === "failed") return root.urgent
    if (s === "queued") return root.warning
    if (s === "in_progress") return root.accent
    return root.dim
  }

  onOpenedChanged: if (opened) {
    root.clearCursor()
    if (panelFlick) {
      panelFlick.contentX = 0
      panelFlick.contentY = 0
    }
  }
  onServersChanged: root.syncCursor()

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
        root.moveCursor(dx, dy)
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
            // Short status pill; errors and loading use the body below.
            detail: Model.stripMarkup(Model.heroDetail(root.status))
            foreground: root.foreground
            fontFamily: root.fontFamily

            iconComponent: Component {
              Text {
                // Same state icon family as the bar: rocket idle, refresh
                // running, hourglass queued, alert on error.
                text: Model.barIcon(root.status)
                textFormat: Text.PlainText
                color: root.isError ? root.urgent : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
              }
            }
          }

          PanelSeparator {
            width: parent.width
            foreground: root.foreground
          }

          // Loading, config error, and no-server states live in one stack so
          // the hero keeps a stable place above them.
          Column {
            width: parent.width
            spacing: Style.spacing.sm
            visible: root.status === null || root.isError || root.servers.length === 0

            Text {
              width: parent.width
              visible: root.status === null
              text: "Loading deployments\u2026"
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
            }

            SkeletonColumn {
              visible: root.status === null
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
              visible: root.isError && text !== ""
              text: Model.errorHelp(root.status)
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
              wrapMode: Text.WordWrap
            }
          }

          Row {
            id: serversRow
            spacing: Style.spacing.huge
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

  // Neutral placeholder bar for the loading skeleton; foreground alpha keeps
  // it legible in every theme.
  component SkeletonBar: Rectangle {
    property real barWidth: 0
    property real barHeight: Style.space(8)
    width: barWidth
    height: barHeight
    implicitWidth: barWidth
    implicitHeight: barHeight
    radius: Style.cornerRadius
    color: Util.alpha(root.foreground, 0.10)
  }

  // One placeholder server column (header, host row, app group with two
  // deployment rows) mirroring the real column's rhythm so the panel keeps
  // its shape when the first snapshot lands. The pulse is skipped when the
  // shell asks for reduced motion.
  component SkeletonColumn: Column {
    id: skeleton
    width: Math.min(parent ? parent.width : root.serverColumnWidth, root.serverColumnWidth)
    spacing: Style.spacing.rowGap

    SequentialAnimation on opacity {
      running: skeleton.visible && !Style.reduceMotion
      loops: Animation.Infinite
      NumberAnimation {
        from: 1.0; to: 0.55
        duration: 700
        easing.type: Easing.InOutSine
      }
      NumberAnimation {
        from: 0.55; to: 1.0
        duration: 700
        easing.type: Easing.InOutSine
      }
    }

    RowLayout {
      width: parent.width
      spacing: Style.spacing.lg

      Item {
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: Style.space(8)
        implicitHeight: Style.space(10)
        Rectangle {
          anchors.centerIn: parent
          width: Style.space(8)
          height: width
          radius: width / 2
          color: Util.alpha(root.foreground, 0.10)
        }
      }

      SkeletonBar {
        Layout.alignment: Qt.AlignVCenter
        barWidth: Style.space(96)
        barHeight: Style.space(10)
      }
    }

    Column {
      width: parent.width
      spacing: Style.spacing.xxs

      SkeletonBar {
        barWidth: skeleton.width * 0.55
        barHeight: Style.space(10)
      }
      SkeletonBar {
        barWidth: skeleton.width * 0.35
      }
    }

    PanelSeparator {
      width: parent.width
      foreground: root.foreground
    }

    Column {
      width: parent.width
      spacing: Style.spacing.md

      SkeletonBar {
        barWidth: skeleton.width * 0.4
        barHeight: Style.space(12)
      }

      Column {
        width: parent.width
        spacing: Style.spacing.sm

        Repeater {
          model: 2
          delegate: Item {
            id: skeletonRow
            required property int index
            width: skeleton.width
            implicitHeight: rowContent.implicitHeight + Style.spacing.rowPaddingX

            RowLayout {
              id: rowContent
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.leftMargin: Style.spacing.controlPaddingX
              anchors.rightMargin: Style.spacing.controlPaddingX
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.xl

              Rectangle {
                Layout.alignment: Qt.AlignVCenter
                width: Style.space(10)
                height: width
                radius: width / 2
                color: Util.alpha(root.foreground, 0.10)
              }

              Column {
                Layout.alignment: Qt.AlignVCenter
                spacing: Style.spacing.xxs

                SkeletonBar {
                  barWidth: skeleton.width
                    * (skeletonRow.index === 0 ? 0.62 : 0.48)
                  barHeight: Style.space(10)
                }
                SkeletonBar {
                  barWidth: skeleton.width * 0.4
                }
              }
            }
          }
        }
      }
    }
  }

  // Trailing affordance shared by every clickable row: it signals "opens the
  // entity in Coolify" and brightens with the row's cursor (Norman signifier).
  component LinkGlyph: Text {
    property bool hasCursor: false
    text: "󰏌"
    textFormat: Text.PlainText
    color: hasCursor ? root.foreground : root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.icon
    Layout.alignment: Qt.AlignVCenter
  }

  // Shared chrome for every clickable row: one cursor contract, one height
  // rule, and one horizontal inset. Host and deployment rows only supply
  // their content and URL.
  component NavRow: CursorSurface {
    id: row
    property string rowId: ""
    property string rowUrl: ""
    readonly property bool clickable: rowUrl !== ""
    default property alias content: rowContent.data

    width: parent ? parent.width : 0
    implicitHeight: rowContent.implicitHeight + Style.spacing.rowPaddingX
    foreground: root.foreground
    accent: root.accent
    hasCursor: root.cursorActive && root.cursorId === row.rowId
    onHasCursorChanged: if (hasCursor) root.revealRow(row)

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      enabled: row.clickable
      cursorShape: row.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
      onEntered: if (row.clickable) root.hoverRow(row.rowId, row.rowUrl)
      onExited: root.leaveRow(row.rowId)
      onClicked: if (row.clickable) {
        root.hoverRow(row.rowId, row.rowUrl)
        root.openUrl(row.rowUrl)
      }
    }

    RowLayout {
      id: rowContent
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.spacing.controlPaddingX
      anchors.rightMargin: Style.spacing.controlPaddingX
      spacing: Style.spacing.xl
    }
  }

  Component {
    id: serverColumnDelegate
    Column {
      id: serverColumn
      width: root.serverColumnWidth
      spacing: Style.spacing.rowGap

      required property var modelData

      readonly property var shownApps: Model.appsWithDeployments(modelData.apps)
      readonly property int hiddenAppCount: (modelData.apps || []).length - shownApps.length
      readonly property string hostUrl: String(modelData.url || "")
      readonly property string hostId: root.hostCursorId(hostUrl)
      readonly property bool online: modelData.online === true

      // ---- Server header -------------------------------------------------
      RowLayout {
        width: parent.width
        spacing: Style.spacing.lg

        // Online / offline dot; the offline label carries the same state in
        // text so color is never the only signal.
        Rectangle {
          Layout.alignment: Qt.AlignVCenter
          width: Style.space(8)
          height: Style.space(8)
          radius: width / 2
          color: serverColumn.online ? root.accent : root.urgent
          opacity: serverColumn.online ? 0.8 : 1.0
        }

        PanelSectionHeader {
          Layout.fillWidth: true
          foreground: root.foreground
          fontFamily: root.fontFamily
          text: Model.stripMarkup(modelData.name || "server")
          elide: Text.ElideRight
          wrapMode: Text.NoWrap
        }

        Text {
          visible: !serverColumn.online
          Layout.alignment: Qt.AlignVCenter
          text: "Offline"
          textFormat: Text.PlainText
          color: root.urgent
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }

      NavRow {
        id: hostRow
        rowId: serverColumn.hostId
        rowUrl: serverColumn.hostUrl

        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.xxs

          Text {
            Layout.fillWidth: true
            text: Model.hostLabel(serverColumn.modelData.url)
            textFormat: Text.PlainText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
          }

          Text {
            Layout.fillWidth: true
            visible: text !== ""
            text: Model.serverActivity(serverColumn.modelData)
            textFormat: Text.PlainText
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
          }
        }

        LinkGlyph {
          visible: hostRow.clickable
          hasCursor: hostRow.hasCursor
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
        text: "No apps on this server"
        textFormat: Text.PlainText
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }
  }

  Component {
    id: appDelegate
    Column {
      width: root.serverColumnWidth
      spacing: Style.spacing.md

      required property var modelData

      PanelSeparator {
        width: parent.width
        foreground: root.foreground
      }

      Column {
        width: parent.width
        spacing: Style.spacing.xxs

        Text {
          width: parent.width
          text: Model.stripMarkup(modelData.name || modelData.uuid || "application")
          textFormat: Text.PlainText
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.subtitle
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
        width: parent.width
        spacing: Style.spacing.sm

        Repeater {
          model: modelData.deployments || []
          delegate: deploymentDelegate
        }
      }
    }
  }

  Component {
    id: deploymentDelegate
    NavRow {
      id: depRow
      required property var modelData

      readonly property bool activeDeployment: Model.isActive(modelData.status)
      readonly property color tone: root.statusColor(modelData.status)

      rowId: root.deploymentCursorId(rowUrl)
      rowUrl: modelData.deploymentUrl || ""
      // Soft selected fill for live deployments; the cursor adds the shared
      // hover/focus treatment on top.
      current: depRow.activeDeployment

      // Status glyph in a fixed slot so every title starts on the same
      // column whether the state is running, queued, finished, or failed.
      Text {
        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: Style.space(18)
        textFormat: Text.PlainText
        text: Model.statusGlyph(modelData.status)
        color: depRow.tone
        font.family: root.fontFamily
        font.pixelSize: Style.font.heading
        horizontalAlignment: Text.AlignHCenter
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.xxs

        Text {
          Layout.fillWidth: true
          text: Model.stripMarkup(Model.deploymentTitle(modelData))
          textFormat: Text.PlainText
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: depRow.activeDeployment
          wrapMode: Text.WordWrap
          maximumLineCount: 2
          elide: Text.ElideRight
        }

        Text {
          Layout.fillWidth: true
          visible: text !== ""
          text: Model.stripMarkup(Model.deploymentMeta(modelData))
          textFormat: Text.PlainText
          color: depRow.tone
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          wrapMode: Text.NoWrap
        }
      }

      LinkGlyph {
        visible: depRow.clickable
        hasCursor: depRow.hasCursor
      }
    }
  }
}

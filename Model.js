.pragma library

function sanitizePlainText(value) {
  var s = value === undefined || value === null ? "" : String(value)
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
}

function clampInt(value, minVal, maxVal) {
  var n = Math.round(Number(value))
  if (isNaN(n)) return minVal
  if (n < minVal) return minVal
  if (n > maxVal) return maxVal
  return n
}

function shortAddress(addr) {
  if (!addr) return ""
  var parts = String(addr).trim().split(":")
  if (parts.length >= 2) {
    return parts[parts.length - 2] + ":" + parts[parts.length - 1]
  }
  return String(addr).slice(-5)
}

function sinkLabel(sink) {
  if (!sink) return ""
  var name = sink.description || sink.name || ""
  if (sink.shortAddr) return name + " (" + sink.shortAddr + ")"
  return name
}

function findSink(sinks, name) {
  if (!sinks || !name) return null
  for (var i = 0; i < sinks.length; i++) {
    if (sinks[i].name === name) return sinks[i]
  }
  return null
}

function statusSummary(active, leftConnected, rightConnected, count, tr) {
  if (active) return tr("status.active")
  if (leftConnected && rightConnected) return tr("status.ready")
  if (count >= 2) return tr("status.selectTwo")
  if (count === 1) return tr("status.needOneMore")
  return tr("status.noSpeakers")
}

import QtQuick
import qs
import ".."

// AssistantFound — what one Assistant run found (today's brief, the latest
// check-in): a caption with its time, its summary, then its items. An urgent
// item carries a warning glyph and the word "Soon", so colour is never the
// only signal. Other people's words (mail, chats, pages): plain text (C4).
Column {
    id: fd
    property var run: null
    property string title: ""
    spacing: Theme.spaceXs
    visible: fd.run !== null

    TextCaption {
        width: fd.width
        text: fd.title + (fd.run && fd.run.at_ms ? " · " + Qt.formatTime(new Date(fd.run.at_ms), "HH:mm") : "")
    }
    TextBody {
        width: fd.width
        visible: text !== ""
        text: fd.run && fd.run.summary ? fd.run.summary : ""
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        elide: Text.ElideRight
        maximumLineCount: 4
    }
    Repeater {
        model: fd.run && fd.run.items ? fd.run.items : []
        Item {
            id: it
            required property var modelData
            width: fd.width
            height: Math.max(mark.implicitHeight, words.implicitHeight)
            Glyph {
                id: mark
                y: Theme.spaceXxs
                text: it.modelData.urgent ? Theme.icWarning : Theme.icChevronRight
                color: it.modelData.urgent ? Theme.warning : Theme.textMuted
                font.pixelSize: Theme.iconSm
            }
            Column {
                id: words
                x: mark.width + Theme.spaceS
                width: it.width - x
                TextBody {
                    width: parent.width
                    text: (it.modelData.urgent ? "Soon: " : "") + (it.modelData.title || "")
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                    maximumLineCount: 2
                }
                TextCaption {
                    width: parent.width
                    visible: text !== ""
                    text: it.modelData.detail || ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                    maximumLineCount: 2
                }
            }
        }
    }
}

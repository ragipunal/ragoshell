#pragma once
#include <QString>
#include <QModelIndex>

QT_BEGIN_NAMESPACE
class QThread;
class QAbstractItemModel;
QT_END_NAMESPACE

#ifdef QT_NO_DEBUG
#define VERIFY(x) (x)
#else //QT_NO_DEBUG
#define VERIFY(x) Q_ASSERT(x)
#endif //QT_NO_DEBUG

namespace RagoShell
{
    namespace QtUtils
    {
        template<typename T>
        QString toQString(const T &value);

        std::string toStdString(const QString &value);

        std::string toStdStringSafe(const QString &value);

        void cleanUpThread(QThread *const thread);

        /// True if text contains typographic curly single/double quotes (U+2018..U+201F).
        bool containsSmartQuotes(const QString &value) noexcept;

        /// Replaces typographic curly quotes (‘ ’ ‚ ‛ -> ' and “ ” „ ‟ -> ") with ASCII quotes.
        QString normalizeSmartQuotes(const QString &value);

        /// macOS key semantics: true when a key press with this text and these modifiers is typing,
        /// not a shortcut. Option (Qt::AltModifier) and Shift choose the character ({ [ ] # $ on
        /// Turkish/German layouts); Command (Qt::ControlModifier) or Control (Qt::MetaModifier) make it
        /// a shortcut. Used to claim QEvent::ShortcutOverride in the code editor.
        bool isMacTypedCharacter(const QString &text, Qt::KeyboardModifiers modifiers) noexcept;

        template<typename Type>
        inline Type item(const QModelIndex &index)
        {
            return static_cast<Type>(index.internalPointer());
        }
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "Emulator.hpp"
#include "Grid.hpp"
#include "Remote.hpp"

#include <QBasicTimer>
#include <QElapsedTimer>
#include <QQuickItem>
#include <QtQml/qqmlregistration.h>

/*!
    A terminal: a program, the screen it prints on and the keyboard for it. The program starts when start() is
    called and ends with the item. Place it on whole pixels of the screen.
*/
class TerminalItem : public QQuickItem {
    Q_OBJECT
    QML_NAMED_ELEMENT(Terminal)

    /*! The font, one in which all letters are as wide, and its size in pixels as Text has it. */
    Q_PROPERTY(QString fontFamily MEMBER family WRITE setFontFamily NOTIFY lookChanged)
    Q_PROPERTY(qreal fontSize MEMBER fontSize WRITE setFontSize NOTIFY lookChanged)
    /*! Colours of text and paper, and the 16 that programs choose from. */
    Q_PROPERTY(QColor foreground READ foreground WRITE setForeground NOTIFY lookChanged)
    Q_PROPERTY(QColor background READ background WRITE setBackground NOTIFY lookChanged)
    Q_PROPERTY(QList<QColor> colours READ palette WRITE setPalette NOTIFY lookChanged)
    /*! Size of one cell. */
    Q_PROPERTY(QSizeF cell READ cell NOTIFY cellChanged)
    /*! The title the program gave its window, or empty. */
    Q_PROPERTY(QString title READ title NOTIFY titleChanged)
    /*!
        While ssh, sftp or mosh-client is in front: "ssh: " and the computer's name, or only "ssh"; else empty.
        It comes from the command line alone, and what is printed cannot change it.
    */
    Q_PROPERTY(QString remote READ remote NOTIFY remoteChanged)
    /*! Rows of the scrollback and the screen together, the first one in view, and how many are. */
    Q_PROPERTY(qreal totalRows READ totalRows NOTIFY viewChanged)
    Q_PROPERTY(qreal firstRow READ firstRow WRITE setFirstRow NOTIFY viewChanged)
    Q_PROPERTY(qreal visibleRows READ visibleRows NOTIFY viewChanged)

public:
    explicit TerminalItem(QQuickItem* parent = nullptr);

    /*!
        Starts a program with its arguments in a folder; the person's shell when \a command is empty. It waits until
        the window can be drawn.
    */
    Q_INVOKABLE void start(const QStringList& command, const QString& folder);
    /*! Puts the selected text on the clipboard. */
    Q_INVOKABLE void copy();
    /*!
        Pastes the clipboard, or with \a chosen what was selected last with the mouse. Text that could run commands is
        only told of by pasteRefused(); after that, pasteAnyway() pastes it.
    */
    Q_INVOKABLE void paste(bool chosen = false);
    Q_INVOKABLE void pasteAnyway();
    Q_INVOKABLE void selectAll() { emulator.selectAll(); }
    /*!
        Returns the name of the program that would end with the terminal, or null when that is only a shell waiting
        for a command. The name comes from outside, and is empty when there is none.
    */
    Q_INVOKABLE QVariant running();
    /*! Scrolls by rows, down when positive. */
    Q_INVOKABLE void scrollBy(qreal rows) { emulator.scrollBy(qRound64(rows)); }

    void setFontFamily(const QString& family);
    void setFontSize(qreal size);
    QColor foreground() const { return colours.foreground; }
    void setForeground(const QColor& colour);
    QColor background() const { return colours.background; }
    void setBackground(const QColor& colour);
    QList<QColor> palette() const { return {colours.palette.begin(), colours.palette.end()}; }
    void setPalette(const QList<QColor>& palette);
    QSizeF cell() const;
    QString title() const { return name; }
    QString remote() const { return watch.tag(); }
    qreal totalRows() const { return qreal(view.total); }
    qreal firstRow() const { return qreal(view.first); }
    void setFirstRow(qreal row);
    qreal visibleRows() const { return qreal(view.rows); }

signals:
    void lookChanged();
    void cellChanged();
    void titleChanged();
    void remoteChanged();
    void viewChanged();
    /*! The program ended with \a status, or could not be started for \a problem. */
    void finished(int status, const QString& problem);
    /*! Nothing can be drawn in this window, for \a reason. The program is not started. */
    void undrawable(const QString& reason);
    /*! What was to be pasted could run commands. */
    void pasteRefused();

protected:
    QSGNode* updatePaintNode(QSGNode* old, UpdatePaintNodeData*) override;
    void componentComplete() override;
    void geometryChange(const QRectF& now, const QRectF& before) override;
    void itemChange(ItemChange change, const ItemChangeData& data) override;
    void timerEvent(QTimerEvent* event) override;
    void keyPressEvent(QKeyEvent* event) override;
    void keyReleaseEvent(QKeyEvent* event) override;
    void inputMethodEvent(QInputMethodEvent* event) override;
    QVariant inputMethodQuery(Qt::InputMethodQuery query) const override;
    void focusInEvent(QFocusEvent* event) override;
    void focusOutEvent(QFocusEvent* event) override;
    void mousePressEvent(QMouseEvent* event) override;
    void mouseMoveEvent(QMouseEvent* event) override;
    void mouseReleaseEvent(QMouseEvent* event) override;
    void hoverMoveEvent(QHoverEvent* event) override;
    void wheelEvent(QWheelEvent* event) override;

private:
    void begin();
    void refit();
    void follow();
    void changeColours();
    void showCursor();
    void hold(QBasicTimer& timer, bool wanted, std::chrono::milliseconds interval);
    QPoint cellAt(QPointF place) const;
    void selectTo(QPointF place);
    bool tellMouse(GhosttyMouseAction action, const QSinglePointEvent& event);

    // What to start, and in which folder, until the window can be drawn.
    std::optional<std::pair<std::vector<std::string>, std::string>> toStart;
    Emulator emulator;
    RemoteWatch watch{emulator};
    QString family = QStringLiteral("monospace"), name;
    qreal fontSize = 14;
    TerminalColours colours;
    CellFont font;
    qreal ratio = 1;
    TerminalView view;
    QBasicTimer telling;
    bool untold = false;
    TerminalCursor writing;

    // How long the cursor is shown or hidden when it blinks, and when it was last used.
    QBasicTimer blink;
    QElapsedTimer sinceUse;
    bool cursorShown = true;
    // What an input method has made so far.
    QString unfinished;
    QString refused;

    QPointF pressedAt;
    QElapsedTimer sincePress;
    int presses = 0;
    bool selecting = false;
    // Whether the button held down was given to the program.
    bool given = false;
    // Scrolls while the mouse is held outside.
    QBasicTimer pulling;
    QPointF pulledTo;
    int wheelTurned = 0;
};

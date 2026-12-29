// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "Emulator.hpp"
#include "Grid.hpp"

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
    Q_PROPERTY(QList<QColor> palette READ palette WRITE setPalette NOTIFY lookChanged)
    /*! Size of one cell. */
    Q_PROPERTY(QSizeF cell READ cell NOTIFY cellChanged)
    /*! The title the program gave its window, or empty. */
    Q_PROPERTY(QString title READ title NOTIFY titleChanged)
    /*! Rows of the scrollback and the screen together, the first one in view, and how many are. */
    Q_PROPERTY(qreal totalRows READ totalRows NOTIFY viewChanged)
    Q_PROPERTY(qreal firstRow READ firstRow WRITE setFirstRow NOTIFY viewChanged)
    Q_PROPERTY(qreal visibleRows READ visibleRows NOTIFY viewChanged)

public:
    explicit TerminalItem(QQuickItem* parent = nullptr);

    /*! Starts a program with its arguments in a folder; the person's shell when \a command is empty. */
    Q_INVOKABLE void start(const QStringList& command, const QString& folder);
    /*! Puts the selected text on the clipboard. */
    Q_INVOKABLE void copy();
    /*! Pastes the clipboard. Text that could run commands is only told of by pasteRefused(), unless \a evenUnsafe. */
    Q_INVOKABLE void paste(bool evenUnsafe = false);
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
    qreal totalRows() const { return qreal(view.total); }
    qreal firstRow() const { return qreal(view.first); }
    void setFirstRow(qreal row);
    qreal visibleRows() const { return qreal(view.rows); }

signals:
    void lookChanged();
    void cellChanged();
    void titleChanged();
    void viewChanged();
    /*! The program ended with \a status, or could not be started for \a problem. */
    void finished(int status, const QString& problem);
    /*! What was to be pasted could run commands. */
    void pasteRefused();

protected:
    QSGNode* updatePaintNode(QSGNode* old, UpdatePaintNodeData*) override;
    void componentComplete() override;
    void geometryChange(const QRectF& now, const QRectF& before) override;
    void itemChange(ItemChange change, const ItemChangeData& data) override;
    void keyPressEvent(QKeyEvent* event) override;
    void keyReleaseEvent(QKeyEvent* event) override;
    void inputMethodEvent(QInputMethodEvent* event) override;
    QVariant inputMethodQuery(Qt::InputMethodQuery query) const override;
    void focusInEvent(QFocusEvent* event) override;
    void focusOutEvent(QFocusEvent* event) override;
    void mousePressEvent(QMouseEvent* event) override;
    void mouseMoveEvent(QMouseEvent* event) override;
    void mouseReleaseEvent(QMouseEvent* event) override;
    void wheelEvent(QWheelEvent* event) override;

private:
    void refit();
    void follow();
    void changeColours();
    QPoint cellAt(QPointF place) const;

    Emulator emulator;
    QString family = QStringLiteral("monospace"), name;
    qreal fontSize = 14;
    TerminalColours colours;
    CellFont font;
    qreal ratio = 1;
    TerminalView view;

    QPoint pressedCell;
    QPointF pressedAt;
    QElapsedTimer sincePress;
    int presses = 0;
    bool selecting = false;
    int wheelTurned = 0;
};

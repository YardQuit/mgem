// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "Emulator.hpp"
#include "Glyphs.hpp"

#include <QQuickWindow>
#include <QSGGeometryNode>
#include <QSGMaterial>
#include <QSGTexture>
#include <memory>
#include <vector>

/** The picture of a terminal's screen in the scene graph. Used by the thread that draws, but for making it. */
class Grid : public QSGTransformNode {
public:
    explicit Grid(QQuickWindow* window);
    ~Grid() override;

    struct Look {
        CellFont font;
        qreal ratio = 1;
        QColor foreground, background;

        bool operator==(const Look&) const = default;
    };

    /** What is shown where the next letter goes. */
    struct Writing {
        /** Whether the window has the keyboard, and whether a blinking cursor is to be seen at the moment. */
        bool active = false, shown = true;
        /** What an input method has made so far, which is no text yet. */
        QString unfinished;
    };

    enum class Drawn {
        All,
        /** There were more new letters than there was time for. The next update draws more of them. */
        Part,
        /** Nothing, as the program wants to print more before it is shown. */
        Nothing
    };

    /** Draws again what changed. */
    Drawn update(Emulator& emulator, const Look& look, const Writing& writing);

private:
    // Where a corner is, in units of the window, and where in the image of the letters, in its pixels.
    struct Vertex {
        float x, y, u, v;
        std::array<uint8_t, 4> ink, paper;
    };
    using Colour = std::array<uint8_t, 4>;
    struct Cell;
    class Material;
    class Shader;
    class Quads;
    struct Row;

    QMatrix4x4 movedBy(int rows) const;
    void followRows();
    void readDetails(const std::vector<uint16_t>& places);
    bool readRow(Row& row);
    void drawRow(int y, bool anew);
    void drawCursor(const Writing& writing);
    void drawUnfinished(const QString& text, int x, int y);
    void drawCursorShape(GhosttyCursorStyle shape, int x, int y, Cell cell);
    Cell readCell(int x, bool selected);
    void add(QRectF place, QRectF source, Colour ink, Colour paper);
    bool addCell(int x, int y, const Cell& cell, Colour nextPaper = {}, bool beside = false);
    void addBlock(int x, int y, QRect part, Colour ink);

    QQuickWindow* window;
    Look look;
    Glyphs glyphs;
    int generation = 0;
    // Whether letters were left for the next picture. Their rows have no cells, so that they are drawn again.
    bool unfinished = false;
    std::unique_ptr<QSGTexture> texture;
    std::unique_ptr<Material> material;
    // The rows from the top of the window, how far they have scrolled since they last began at the top, and what moves
    // them all by that.
    std::vector<Row*> rows;
    int scrolled = 0;
    QSGTransformNode* lines;
    Quads* cursor;
    std::vector<Vertex> vertices;
    std::vector<uint64_t> details;

    GhosttyRenderState state = nullptr;
    GhosttyRenderStateRowIterator iterator = nullptr;
    GhosttyRenderStateRowCells cells = nullptr;
    GhosttyRenderStateColors colours;
};

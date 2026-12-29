// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <QPainter>

/**
 * Draws a sign that is made of lines and areas and has to meet its neighbours: lines and corners of boxes, blocks,
 * Braille and the arrows of status lines. Returns false for other signs, which a font has. Draws in white from the
 * origin over a cell; line is how thick a light line is.
 */
bool drawSign(QPainter& painter, char32_t sign, QSize cell, int line);

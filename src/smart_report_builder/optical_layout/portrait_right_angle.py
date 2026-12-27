"""縦型の直角配置。側面図と同じ縮尺で、背面図・平面図を空き領域に置く。"""

from __future__ import annotations

import math
from copy import copy
from dataclasses import dataclass, replace

from .labels import TagPlacer, text_width

# 描画範囲の下端は注釈の 4pt 上。さらに 10pt 空け、注釈から 14pt 離す。
BOTTOM_EXTRA_GAP = 10.0


@dataclass
class _Block:
    key: str
    items: list
    w: float
    h: float
    mask: int = 0
    origin: tuple[float, float] = (0.0, 0.0)
    padded: int = 0


class _Grid:
    def __init__(self, area, cell: float = 5.0):
        self.L, self.T, self.W, self.H = area
        self.c = cell
        self.nx = max(1, int(math.ceil(self.W / cell)))
        self.ny = max(1, int(math.ceil(self.H / cell)))
        self.stride = self.nx + 4

    def mask(self, boxes, ox: float, oy: float, pad: float = 0.0, clip: bool = False) -> int:
        rows: dict[int, int] = {}
        c = self.c
        for b in boxes:
            x0 = math.floor((b[0] - ox - pad) / c)
            x1 = math.floor((b[2] - ox + pad) / c)
            y0 = math.floor((b[1] - oy - pad) / c)
            y1 = math.floor((b[3] - oy + pad) / c)
            if clip:
                if x1 < 0 or y1 < 0 or x0 >= self.nx or y0 >= self.ny:
                    continue
                x0, x1 = max(0, x0), min(self.nx - 1, x1)
                y0, y1 = max(0, y0), min(self.ny - 1, y1)
            else:
                x0, y0 = max(0, x0), max(0, y0)
            bits = ((1 << (x1 - x0 + 1)) - 1) << x0
            for y in range(y0, y1 + 1):
                rows[y] = rows.get(y, 0) | bits
        result = 0
        for y, bits in rows.items():
            result |= bits << (y * self.stride)
        return result

    def shift(self, block: _Block, x: int, y: int) -> int:
        offset = (y - block.padded) * self.stride + x - block.padded
        return block.mask << offset if offset >= 0 else block.mask >> -offset

    def limits(self, block: _Block) -> tuple[int, int]:
        return (
            math.floor((self.W - block.w) / self.c + 1e-6),
            math.floor((self.H - block.h) / self.c + 1e-6),
        )

    def rect(self, block: _Block, x: int, y: int):
        left, top = self.L + x * self.c, self.T + y * self.c
        return left, top, left + block.w, top + block.h


def _overlap(a, b, pad: float = 0.0) -> float:
    w = min(a[2], b[2] + pad) - max(a[0], b[0] - pad)
    h = min(a[3], b[3] + pad) - max(a[1], b[1] - pad)
    return w * h if w > 0.3 and h > 0.3 else 0.0


def _distance(a, b) -> float:
    dx = max(0.0, a[0] - b[2], b[0] - a[2])
    dy = max(0.0, a[1] - b[3], b[1] - a[3])
    return math.hypot(dx, dy)


def _segments(it):
    """斜めの線は、線に沿った小さな枠に分けて空き領域を残す。"""
    from . import scene as S

    b = S._item_box(it)
    if b is None:
        return []
    if isinstance(it, S.Line) and abs(it.x2 - it.x1) > 1.0 and abs(it.y2 - it.y1) > 1.0:
        n = max(1, math.ceil(math.hypot(it.x2 - it.x1, it.y2 - it.y1) / 12.0))
        out = []
        for i in range(n):
            ax = it.x1 + (it.x2 - it.x1) * i / n
            ay = it.y1 + (it.y2 - it.y1) * i / n
            bx = it.x1 + (it.x2 - it.x1) * (i + 1) / n
            by = it.y1 + (it.y2 - it.y1) * (i + 1) / n
            out.append((min(ax, bx), min(ay, by), max(ax, bx), max(ay, by)))
        return out
    return [b]


def _normalized(ctx):
    """背面画像の元データの大きさによらず、側面図のカメラの幅に揃える。"""
    from . import scene as S

    factors = {}
    for cam in ctx.layout.cameras:
        if not cam.ok or cam.camera is None:
            continue
        side = cam.camera.part
        c0 = side.content_box()
        cross = min(c0[2] - c0[0], c0[3] - c0[1])
        rear = ctx.lib.rear_part(cam.spec.camera_model)
        if rear is None or cross <= 0:
            continue
        r0 = rear.content_box()
        size = max(r0[2] - r0[0], r0[3] - r0[1])
        if size > 0:
            factors[cam.id] = cross / size

    def resized(t):
        f = factors.get(t.owner, 1.0)
        if t.kind == "picture" and t.name == f"{t.owner}_カメラ背面" and f != 1.0:
            return replace(t, w=t.w * f, h=t.h * f)
        return t

    out = copy(ctx)
    out.tops = [resized(t) for t in ctx.tops]
    rears = []
    x = 0.0
    for original in ctx.rears:
        t = resized(original)
        lo, hi, _ = t.extent()
        if rears:
            x += S.REAR_GAP
        t = replace(t, x=t.x + x - lo)
        rears.append(t)
        x += hi - lo
    out.rears = rears
    out.rbox = S.rear_bbox(rears)
    if ctx.do_top:
        out.tbox = S.top_bbox(out.tops)
    return out


def portrait_right_angle(ctx):
    from . import scene as S

    ctx = _normalized(ctx)
    if not ctx.do_front:
        return _without_front(ctx)
    other_pattern = (ctx.layout.stage.pattern or "並列") != "直角"
    P = ctx.P
    original_area = ctx.area
    L, T, W, H = ctx.area
    H = max(1.0, H - min(BOTTOM_EXTRA_GAP, H * 0.1))
    ctx.area = (L, T, W, H)
    grid = _Grid(ctx.area)
    obstacles = [tuple(o) for o in ctx.obstacles]
    base = grid.mask(obstacles, L, T, pad=3.0, clip=True)

    def block(key, items, origin=(0.0, 0.0), rectangle=True):
        boxes = S._ra_boxes(items)
        if not boxes:
            return None
        u = S._ra_union(boxes)
        dx, dy = -u[0], -u[1]
        S._nudge_items(items, dx, dy)
        w, h = u[2] - u[0], u[3] - u[1]
        if rectangle:
            mask = grid.mask([(0.0, 0.0, w, h)], 0.0, 0.0)
            padded = 0
        else:
            local = [b for it in items for b in _segments(it)]
            # 側面図の周囲に間隔を取り、設定一覧や別の図が接しないようにする。
            mask = grid.mask(local, -2 * grid.c, -2 * grid.c, pad=5.0)
            padded = 2
        return _Block(key, items, w, h, mask, (origin[0] + dx, origin[1] + dy), padded)

    def caption(items, key, text):
        if not items:
            return items
        u = S._ra_union(S._ra_boxes(items))
        cw = text_width(text, 9) + 6.0
        cap = S.Text(P + "caption_" + key, text, u[0], u[1] - S.CAPTION_H - 2.0,
                     cw, S.CAPTION_H, 9, S._caption(), kind="caption")
        if key == "front":
            _place_front_caption(cap, items, ctx)
        return [cap, *items]

    cache = {}

    def draw(s):
        if s in cache:
            return cache[s]
        result = {}
        tmp = S.Scene("", 0, 0, (0, 0, 0, 0), s, [])
        dims = ctx.make_dims(s) if ctx.make_dims else ctx.dims
        S._front(tmp, ctx.layout, dims, s, 0.0, 0.0, TagPlacer(-5000, 5000, -5000, 5000), P)
        S._split_camera_cable_dims(tmp, ctx.layout, P)
        _separate_wd_from_lights(tmp.items, ctx)
        _clear_labels(tmp.items)
        _compact_front(tmp.items, ctx)
        _separate_front_annotations(tmp.items, ctx)
        if len(ctx.layout.lights) > 1:
            _restore_dimension_proximity(tmp.items, ctx)
        if other_pattern:
            _resolve_remaining_annotations(tmp.items)
        result["front"] = block("front", caption(tmp.items, "front", "正面図(横から)"), rectangle=False)

        if ctx.do_top:
            tmp = S.Scene("", 0, 0, (0, 0, 0, 0), s, [])
            tx0, tx1, _ = ctx.tbox
            S._top(tmp, ctx.layout, ctx.tops, s, 0.0, 0.0,
                   TagPlacer(s * tx0 - 12.0, s * tx1 + 12.0, -5000, 5000), P)
            _clear_labels(tmp.items)
            if other_pattern:
                _bring_top_labels_closer(tmp.items, ctx)
            result["top"] = block("top", caption(tmp.items, "top", "平面図(上から)"))

        rears = []
        if ctx.do_rear and ctx.rears:
            for stacked in (False, True):
                tmp = S.Scene("", 0, 0, (0, 0, 0, 0), s, [])
                slots = []
                for t in ctx.rears:
                    lo, hi, _ = t.extent()
                    slots.append(max(s * (hi - lo), text_width(S._rear_label(t), S.REAR_LABEL_SIZE) + 4.0))
                width = max(slots) if stacked else sum(slots) + max(s * S.REAR_GAP, 8.0) * (len(slots) - 1)
                S._place_rear(tmp, ctx, s, 0.0, width, 0.0, stack=stacked)
                rears.append(block("rear", caption(tmp.items, "rear", "背面図(後ろから)"),
                                   tmp.rear_origin or (0.0, 0.0)))
                if len(ctx.rears) < 2:
                    break
        cache[s] = result, rears
        return result, rears

    settings_blocks = _settings_blocks(ctx, block)

    # 上部のカメラ情報。その右側は、設定一覧や小さい図に使える。
    info = [o for o in obstacles if (o[2] - o[0]) >= 120 and o[1] < T + H * 0.4 and o[3] > T + 10]
    info_bottom = max((o[3] for o in info), default=T)
    info_right = max((o[2] for o in info), default=L)

    def positions(b, occupied, score, step=2, limit=8):
        mx, my = grid.limits(b)
        if mx < 0 or my < 0:
            return []
        xs = list(range(0, mx + 1, step))
        ys = list(range(0, my + 1, step))
        if xs[-1] != mx:
            xs.append(mx)
        if ys[-1] != my:
            ys.append(my)
        candidates = []
        for y in ys:
            for x in xs:
                value = score(x, y)
                if value < 1e8:
                    candidates.append((value, x, y))
        candidates.sort(key=lambda v: v[0])
        found = []
        for _, x, y in candidates:
            m = grid.shift(b, x, y)
            if m & occupied:
                continue
            # 近い候補ばかりを選ばず、別の空き領域も試す。
            if any(abs(x - a[0]) * grid.c < 45 and abs(y - a[1]) * grid.c < 35 for a in found):
                continue
            found.append((x, y, m))
            if len(found) >= limit:
                break
        return found

    def attempt(s):
        views, rears = draw(s)
        front = views.get("front")
        if front is None:
            return None
        fmx, fmy = grid.limits(front)
        if fmx < 0 or fmy < 0:
            return None
        top = views.get("top")
        for b in [top, *rears[:1]]:
            if b is not None:
                bx, by = grid.limits(b)
                if bx < 0 or by < 0:
                    return None

        front_boxes = S._ra_boxes(front.items)
        xs = {round(fmx * i / 8) for i in range(9)}
        ys = {0, fmy, round(fmy * 0.5), round(fmy * 0.25), round(fmy * 0.75)}
        for o in obstacles:
            yy = math.ceil((o[3] + 4.0 - T) / grid.c)
            if 0 <= yy <= fmy:
                ys.add(yy)
            # カメラ情報の右側へ、側面図の上部を入れる位置。
            upper = [b for b in front_boxes if T + b[1] < o[3] + 4.0]
            if upper:
                xx = math.ceil((o[2] + 4.0 - L - min(b[0] for b in upper)) / grid.c)
                if 0 <= xx <= fmx:
                    xs.add(xx)

        front_positions = []
        for x in sorted(xs, reverse=True):
            for y in sorted(ys):
                m = grid.shift(front, x, y)
                left, upper_y = L + x * grid.c, T + y * grid.c
                # カメラ情報との間隔は実際の座標で判定し、格子による余白の増加を防ぐ。
                hits_template = any(
                    b[0] + left < o[2] + 3.0 and o[0] - 3.0 < b[2] + left
                    and b[1] + upper_y < o[3] + 3.0 and o[1] - 3.0 < b[3] + upper_y
                    for o in obstacles for b in front_boxes
                )
                if not hits_template:
                    front_positions.append((x, y, m))

        # 上から使い、右側を優先する。
        front_positions.sort(key=lambda p: p[1] * 0.65 + (fmx - p[0]) * 0.35)

        settings_cache = {}

        def search_settings(occupied):
            if not ctx.settings:
                return []
            if occupied in settings_cache:
                return settings_cache[occupied]
            answer = None
            for sb in settings_blocks:
                def score(x, y, sb=sb):
                    r = grid.rect(sb, x, y)
                    # カメラ情報の右、または左下の空きを使う。
                    if info and r[0] >= info_right and r[3] <= info_bottom + 8.0:
                        return (r[1] - T) * 0.5 + (r[0] - info_right) * 0.25
                    upper = 180.0 + (r[1] - T) + 0.25 * (L + W - r[2])
                    lower = 180.0 + (T + H - r[3]) + 0.25 * (r[0] - L)
                    return min(upper, lower)
                found = positions(sb, occupied, score, step=2, limit=1)
                if found:
                    answer = [(sb, found[0])]
                    break
            settings_cache[occupied] = answer
            return answer

        cameras = [
            S._item_box(it) for it in front.items
            if isinstance(it, S.Pic) and it.name.endswith("_カメラ")
        ]

        for mode in (0, 1, 2):
            budget = 0
            for fp in front_positions:
                occupied = base | fp[2]
                fr = grid.rect(front, fp[0], fp[1])
                anchor_x = (fr[0] + fr[2]) / 2
                if cameras:
                    upper_cam = min(cameras, key=lambda b: b[1])
                    anchor_x = fr[0] + (upper_cam[0] + upper_cam[2]) / 2

                def before_front(r, rear_view=False):
                    if mode == 2:
                        return True
                    cx = (r[0] + r[2]) / 2
                    if r[2] <= fr[0] + 1 or r[1] >= fr[3] - 1:
                        return True
                    if mode == 0 or rear_view:
                        return cx <= anchor_x + 10
                    # 平面図は側面図の L 字の内側も使う。
                    return True

                rear_options = rears if rears else [None]
                for rear in rear_options:
                    if rear is None:
                        rear_positions = [None]
                    else:
                        def rear_score(x, y, rear=rear):
                            r = grid.rect(rear, x, y)
                            if not before_front(r, rear_view=True):
                                return 1e9
                            return (r[0] - L) * 0.8 + (r[1] - T) * 0.65
                        rear_positions = positions(rear, occupied, rear_score, limit=6)

                    for rp in rear_positions:
                        occ2 = occupied | (rp[2] if rp else 0)
                        rr = grid.rect(rear, rp[0], rp[1]) if rear is not None else None

                        if top is None:
                            top_positions = [None]
                        else:
                            def top_score(x, y):
                                r = grid.rect(top, x, y)
                                if not before_front(r):
                                    return 1e9
                                cx = (r[0] + r[2]) / 2
                                value = (r[0] - L) * 0.25 + (r[1] - T) * 0.35
                                if rr is not None:
                                    if mode < 2:
                                        # 背面図の右、または背面図の下に平面図を置く。
                                        right = r[0] >= rr[2] - 1.0
                                        below = r[1] >= rr[3] - 1.0
                                        if not (right or below):
                                            return 1e9
                                    value += 0.35 * _distance(r, rr)
                                if mode == 1 and cx > anchor_x + 10:
                                    value += 40.0
                                return value
                            top_positions = positions(top, occ2, top_score, limit=6)

                        for tp in top_positions:
                            occ3 = occ2 | (tp[2] if tp else 0)
                            placed_settings = search_settings(occ3)
                            budget += 1
                            if placed_settings is not None:
                                placed = [("front", front, fp)]
                                if rear is not None:
                                    placed.append(("rear", rear, rp))
                                if top is not None:
                                    placed.append(("top", top, tp))
                                placed.extend(("settings", sb, sp) for sb, sp in placed_settings)
                                return placed
                            if budget > 100:
                                break
                        if budget > 100:
                            break
                    if budget > 100:
                        break
                if budget > 100:
                    break
        return None

    # 順序を優先した配置と、空き領域を広く使う配置を比べる。
    # mode 0 は上の探索で最初に試すため、同じ縮尺なら順序どおりの配置になる。
    if ctx.fixed:
        result = attempt(ctx.fixed)
        chosen = (ctx.fixed, result) if result is not None else None
    else:
        body = S.front_parts_bbox(ctx.layout)
        bw, bh = max(body[2] - body[0], 1.0), max(body[3] - body[1], 1.0)
        hi = min(1.0, W / bw, H / bh)
        lo = 0.02
        result = attempt(hi)
        if result is not None:
            chosen = (hi, result)
        else:
            chosen = None
            for _ in range(9):
                mid = (lo + hi) / 2.0
                result = attempt(mid)
                if result is not None:
                    lo, chosen = mid, (mid, result)
                else:
                    hi = mid
                if hi - lo < 0.004:
                    break
    if chosen is None:
        return None

    s, placed = chosen
    sc = ctx.new_scene(s, "stack")
    sc.area = original_area
    for key, b, pos in placed:
        x, y = L + pos[0] * grid.c, T + pos[1] * grid.c
        S._nudge_items(b.items, x, y)
        sc.items.extend(b.items)
        if key in ("front", "top", "rear"):
            setattr(sc, key + "_origin", (b.origin[0] + x, b.origin[1] + y))
            sc.regions[{"front": "front", "top": "left", "rear": "rear"}[key]] = (x, y, b.w, b.h)
    if other_pattern:
        _final_spacing(sc, ctx, placed)
    return sc


def _wrap(line: str, width: float, size: float) -> list[str]:
    if text_width(line, size) <= width:
        return [line]
    out = []
    current = ""
    for ch in line:
        if current and text_width(current + ch, size) > width:
            cut = max(current.rfind("、"), current.rfind(" "))
            if cut >= len(current) // 3 and cut > 0:
                out.append(current[:cut + 1].rstrip())
                current = current[cut + 1:] + ch
            else:
                out.append(current)
                current = ch
        else:
            current += ch
    if current:
        out.append(current)
    return out


def _settings_blocks(ctx, block):
    from . import scene as S

    if not ctx.settings:
        return []
    original = list(ctx.settings)
    L, T, W, H = ctx.area
    size = 7.0
    result = []

    def make(groups):
        items = []
        x = 0.0
        for i, group in enumerate(groups):
            w = max(text_width(line, size) for line in group) + 10.0
            h = len(group) * size * 1.3 + 3.0
            name = ctx.P + ("settings" if i == 0 else f"settings_{i + 1}")
            items.append(S.Text(name, "\n".join(group), x, 0.0, w, h, size, S._note(),
                                wrap=True, kind="settings"))
            x += w + 4.0
        b = block("settings", items)
        if b.w <= W and b.h <= H:
            result.append(b)

    info = [o for o in ctx.obstacles if (o[2] - o[0]) >= 120 and o[1] < T + H * 0.4 and o[3] > T + 10]
    if info:
        right_space = L + W - max(o[2] for o in info) - 12.0
        if right_space >= 90.0:
            wrapped = [part for line in original for part in _wrap(line, right_space - 12.0, size)]
            make([wrapped])

    for columns in (1, 2, 3):
        if columns > 1 and len(original) < columns * 2:
            continue
        count = math.ceil(len(original) / columns)
        groups = [original[i:i + count] for i in range(0, len(original), count)]
        make(groups)
    return result


def _obstacle_list(items, exclude=None, texts=None):
    from . import scene as S

    out = []
    for other in items:
        if other is exclude:
            continue
        if isinstance(other, S.Text):
            if texts is not None and id(other) not in texts:
                continue
            b = S._item_box(other)
            if b:
                out.append((b[0] - 1.0, b[1] - 0.7, b[2] + 1.0, b[3] + 0.7))
            continue
        for b in _segments(other):
            if isinstance(other, S.Line):
                b = (b[0] - 0.8, b[1] - 0.8, b[2] + 0.8, b[3] + 0.8)
            out.append(b)
    return out


def _anchor(label, items):
    """文字が説明する寸法線、または機器の範囲。"""
    from . import scene as S

    name = label.name or ""
    if label.kind == "dim" and "寸法値" in name:
        target = name.replace("寸法値", "寸法線")
        for it in items:
            if isinstance(it, S.Line) and it.name == target:
                return S._item_box(it)
    if label.kind == "label" and name.endswith("_ラベル"):
        stem = name[:-len("_ラベル")]
        boxes = [
            S._item_box(it) for it in items
            if isinstance(it, (S.Pic, S.Box)) and (
                it.name == stem + "_照明" or it.name == stem + "_カメラ" or it.name == stem + "_レンズ"
            )
        ]
        if boxes:
            return S._ra_union(boxes)
    return None


def _clear_labels(items):
    """同じ図の中で、寸法値・カメラ名・照明名が重ならない位置へ文字を移す。"""
    from . import scene as S

    texts = [it for it in items if isinstance(it, S.Text) and it.kind in ("dim", "label")]
    offsets = []
    for radius in (3, 6, 9, 12, 16, 20, 25, 30, 36, 44, 52):
        for dx, dy in (
            (0, -radius), (0, radius), (-radius, 0), (radius, 0),
            (-radius, -radius), (radius, -radius), (-radius, radius), (radius, radius),
            (-radius / 2, -radius), (radius / 2, -radius),
            (-radius / 2, radius), (radius / 2, radius),
            (-radius, -radius / 2), (radius, -radius / 2),
            (-radius, radius / 2), (radius, radius / 2),
        ):
            offsets.append((math.hypot(dx, dy), dx, dy))
    offsets.sort()

    order = [t for t in texts if t.kind == "label"] + [t for t in texts if t.kind == "dim"]
    settled = {id(t) for t in items if isinstance(t, S.Text) and t.kind in ("caption", "settings")}
    for pass_no in range(2):
        for label in order:
            obstacles = _obstacle_list(items, label, settled if pass_no == 0 else None)
            anchor = _anchor(label, items)

            def overlap(b):
                total = 0.0
                for o in obstacles:
                    if b[0] < o[2] and o[0] < b[2] and b[1] < o[3] and o[1] < b[3]:
                        total += _overlap(b, o)
                return total

            current = S._item_box(label)
            initial = overlap(current)
            if initial > 0.5:
                best_value = initial
                best = (0.0, 0.0)
                for distance, dx, dy in offsets:
                    b = (current[0] + dx, current[1] + dy, current[2] + dx, current[3] + dy)
                    if anchor is not None and _distance(b, anchor) > max(18.0, _distance(current, anchor) + 2.0):
                        continue
                    value = overlap(b)
                    if value < best_value - 0.01:
                        best_value = value
                        best = (dx, dy)
                    if value <= 0.01:
                        break
                label.x += best[0]
                label.y += best[1]
            settled.add(id(label))


def _extent_cost(u, ctx) -> float:
    L, T, W, H = ctx.area
    info = [o for o in ctx.obstacles if (o[2] - o[0]) >= 120 and o[1] < T + H * 0.4 and o[3] > T + 10]
    bottom = max((o[3] for o in info), default=T)
    available_h = max(H * 0.4, T + H - bottom - 4.0)
    w = (u[2] - u[0]) / W
    h = (u[3] - u[1]) / available_h
    return max(w, h) + 0.12 * (w + h)


def _compact_front(items, ctx):
    """図の外側へ大きく出る文字を機器の横へ移し、同じ領域で図を大きく描けるようにする。"""
    from . import scene as S

    if not items:
        return
    by_name = {it.name: it for it in items}
    for cam in ctx.layout.cameras:
        label = by_name.get(f"{ctx.P}{cam.id}_ラベル")
        camera = by_name.get(f"{ctx.P}{cam.id}_カメラ")
        if not isinstance(label, S.Text) or camera is None:
            continue
        cb = S._item_box(camera)
        lens = by_name.get(f"{ctx.P}{cam.id}_レンズ")
        parts = [cb] + ([S._item_box(lens)] if lens is not None else [])
        others = [it for it in items if it is not label]
        other_boxes = S._ra_boxes(others)
        if not other_boxes:
            continue
        obstacles = _obstacle_list(others)
        current = S._item_box(label)
        base_u = S._ra_union(other_boxes)
        best_cost = _extent_cost(S._ra_union([base_u, current]), ctx)
        best = None
        w, h = label.w, label.h
        candidates = []
        for b in parts:
            cx, cy = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
            for gap in (4.0, 10.0, 18.0, 28.0, 40.0):
                for yy in (b[1], cy - h / 2, b[3] - h):
                    candidates.append((b[2] + gap, yy))
                    candidates.append((b[0] - gap - w, yy))
                for xx in (b[0], cx - w / 2, b[2] - w):
                    candidates.append((xx, b[1] - gap - h))
                    candidates.append((xx, b[3] + gap))
        for x, y in candidates:
            b = (x, y, x + w, y + h)
            if any(_overlap(b, o) for o in obstacles):
                continue
            new_u = S._ra_union([base_u, b])
            old_u = S._ra_union([base_u, current])
            # 幅を減らすために高さを増やす移動は避ける。
            if new_u[3] - new_u[1] > old_u[3] - old_u[1] + 0.5:
                continue
            cost = _extent_cost(new_u, ctx) + 0.00001 * _distance(b, cb)
            if cost < best_cost - 0.008:
                best_cost = cost
                best = (x, y)
        if best is not None:
            label.x, label.y = best

    # 下端や左右端からはみ出す寸法値を、寸法線の反対側へ移せるなら移す。
    for label in [it for it in items if isinstance(it, S.Text) and it.kind == "dim"]:
        anchor = _anchor(label, items)
        if anchor is None:
            continue
        others = [it for it in items if it is not label]
        base_u = S._ra_union(S._ra_boxes(others))
        current = S._item_box(label)
        best_cost = _extent_cost(S._ra_union([base_u, current]), ctx)
        if _extent_cost(base_u, ctx) >= best_cost - 1e-6:
            continue
        obstacles = _obstacle_list(others)
        w, h = current[2] - current[0], current[3] - current[1]
        ax, ay = (anchor[0] + anchor[2]) / 2, (anchor[1] + anchor[3]) / 2
        candidates = [
            (anchor[0] - 3.0 - w, ay - h / 2),
            (anchor[2] + 3.0, ay - h / 2),
            (ax - w / 2, anchor[1] - 3.0 - h),
            (ax - w / 2, anchor[3] + 3.0),
            (current[0], base_u[3] - h),
            (current[0], base_u[1]),
            (base_u[0], current[1]),
            (base_u[2] - w, current[1]),
        ]
        best = None
        for x, y in candidates:
            b = (x, y, x + w, y + h)
            if _distance(b, anchor) > 8.0 or any(_overlap(b, o) for o in obstacles):
                continue
            cost = _extent_cost(S._ra_union([base_u, b]), ctx)
            if cost < best_cost - 0.003:
                best_cost = cost
                best = (x - current[0], y - current[1])
        if best is not None:
            label.x += best[0]
            label.y += best[1]


def _place_front_caption(cap, items, ctx):
    """側面図の見出しを、図の上または上側カメラの横のうち、図を大きくできる位置に置く。"""
    from . import scene as S

    u = S._ra_union(S._ra_boxes(items))
    cameras = [it for it in items if isinstance(it, S.Pic) and it.name.endswith("_カメラ")]
    top_items = [b for b in S._ra_boxes(items) if b[1] <= u[1] + 30.0]
    x = min((b[0] for b in top_items), default=u[0])
    candidates = [(x, u[1] - S.CAPTION_H - 2.0)]
    if cameras:
        cam = min(cameras, key=lambda it: S._item_box(it)[1])
        cb = S._item_box(cam)
        label = next((it for it in items if isinstance(it, S.Text)
                      and it.name == cam.name[:-len("_カメラ")] + "_ラベル"), None)
        anchors = [cb]
        if label is not None:
            anchors.append(S._item_box(label))
        for b in anchors:
            candidates.extend([
                (b[2] + 5.0, b[1]),
                (b[0] - 5.0 - cap.w, b[1]),
                (b[0], b[1] - cap.h - 3.0),
                (b[2] + 5.0, b[1] - cap.h - 3.0),
                (b[0], b[3] + 3.0),
            ])
        if label is not None:
            lb = S._item_box(label)
            # カメラ名を横へ移した場合は、見出しをカメラ名の上に揃える。
            above = (lb[0], lb[1] - cap.h - 2.0, lb[0] + cap.w, lb[1] - 2.0)
            if lb[0] >= cb[2] and above[1] >= u[1] - 0.5:
                if not any(_overlap(above, o) for o in _obstacle_list(items)):
                    cap.x, cap.y = above[0], above[1]
                    return
        # カメラの上端付近で、右側の空いている位置を探す。
        for dy in (0.0, 16.0, 32.0, 48.0):
            for dx in (5.0, 20.0, 35.0):
                candidates.append((cb[2] + dx, max(u[1], cb[1] + dy)))

    obstacles = _obstacle_list(items)
    best = None
    for i, (cx, cy) in enumerate(candidates):
        b = (cx, cy, cx + cap.w, cy + cap.h)
        if any(_overlap(b, o) for o in obstacles):
            continue
        cost = _extent_cost(S._ra_union([u, b]), ctx)
        # 同じ大きさなら、従来どおり図の上に置く。
        if cameras:
            cost += 0.00002 * _distance(b, S._item_box(min(cameras, key=lambda it: S._item_box(it)[1])))
        if i == 0:
            cost -= 0.004
        if best is None or cost < best[0]:
            best = (cost, cx, cy)
    if best is None:
        cap.x, cap.y = candidates[0]
    else:
        cap.x, cap.y = best[1], best[2]
    if cameras:
        cam = min(cameras, key=lambda it: S._item_box(it)[1])
        label = next((it for it in items if isinstance(it, S.Text)
                      and it.name == cam.name[:-len("_カメラ")] + "_ラベル"), None)
        if label is not None and abs(cap.x - label.x) < 2.0 and 0 <= cap.y - (label.y + label.h) <= 5.0:
            # 見出しをカメラ名より上に置く。
            top, original_cap_y = label.y, cap.y
            cap.y = top
            label.y = top + cap.h + 2.0
            lb = S._item_box(label)
            cb = S._item_box(cap)
            others = [it for it in items if it is not label]
            if (any(_overlap(lb, o) for o in _obstacle_list(others))
                    or any(_overlap(cb, o) for o in _obstacle_list(items))):
                label.y = top
                cap.y = original_cap_y


def _move_text_to(label, x: float, y: float) -> None:
    from . import scene as S

    b = S._item_box(label)
    label.x += x - b[0]
    label.y += y - b[1]


def _annotation_candidates(label, anchor, allow_horizontal: bool = False):
    """寸法線や機器の周囲で、文字を置ける候補 (x, y, 横書きにするか)。"""
    from . import scene as S

    out = []
    variants = [(S._item_box(label), False)]
    if allow_horizontal and abs(label.rot % 180.0) > 1.0:
        variants.append(((0.0, 0.0, label.w, label.h), True))
    ax, ay = (anchor[0] + anchor[2]) / 2, (anchor[1] + anchor[3]) / 2
    for box, horizontal in variants:
        w, h = box[2] - box[0], box[3] - box[1]
        if label.kind == "dim":
            vertical = (anchor[3] - anchor[1]) > (anchor[2] - anchor[0])
            if vertical:
                ys = [ay - h / 2]
                for f in (0.0, 0.25, 0.75, 1.0):
                    ys.append(anchor[1] + (anchor[3] - anchor[1]) * f - h / 2)
                ys += [anchor[1] - h - 3.0, anchor[3] + 3.0]
                for gap in (2.5, 5.0, 9.0, 14.0, 20.0):
                    for y in ys[:5]:
                        out.append((anchor[0] - gap - w, y, horizontal))
                        out.append((anchor[2] + gap, y, horizontal))
                for y in ys[5:]:
                    for dx in (0.0, -w / 2 - 3.0, w / 2 + 3.0):
                        out.append((ax - w / 2 + dx, y, horizontal))
            else:
                xs = [ax - w / 2]
                for f in (0.0, 0.25, 0.75, 1.0):
                    xs.append(anchor[0] + (anchor[2] - anchor[0]) * f - w / 2)
                for gap in (2.5, 5.0, 9.0, 14.0, 20.0):
                    for x in xs:
                        out.append((x, anchor[1] - gap - h, horizontal))
                        out.append((x, anchor[3] + gap, horizontal))
                for x in (anchor[0] - w - 3.0, anchor[2] + 3.0):
                    for dy in (0.0, -h / 2 - 3.0, h / 2 + 3.0):
                        out.append((x, ay - h / 2 + dy, horizontal))
        else:
            for gap in (3.0, 6.0, 10.0, 15.0, 21.0, 28.0, 36.0):
                for x in (anchor[0], ax - w / 2, anchor[2] - w,
                          anchor[2] + 3.0, anchor[0] - w - 3.0):
                    out.append((x, anchor[1] - gap - h, horizontal))
                    out.append((x, anchor[3] + gap, horizontal))
                for y in (anchor[1], ay - h / 2, anchor[3] - h,
                          anchor[1] - h - 3.0, anchor[3] + 3.0):
                    out.append((anchor[0] - gap - w, y, horizontal))
                    out.append((anchor[2] + gap, y, horizontal))
    return out


def _annotation_obstacles(label, items):
    from . import scene as S

    own = label.name.replace("寸法値", "寸法線") if label.kind == "dim" and "寸法値" in label.name else None
    out = []
    for other in items:
        if other is label:
            continue
        if isinstance(other, S.Text):
            pad = 3.0
        elif isinstance(other, S.Line):
            pad = 1.2 if other.name == own else 2.5
        else:
            pad = 2.0
        for b in _segments(other):
            if isinstance(other, S.Text):
                # 横に並ぶ二つのラベルが一つの文字列に見えないよう間隔を取る。
                b = (b[0] - 3.0, b[1], b[2] + 3.0, b[3])
            out.append((b, pad))
    return out


def _clearance_penalty(b, obstacles) -> float:
    total = 0.0
    for o, pad in obstacles:
        if b[0] >= o[2] + pad or o[0] >= b[2] + pad or b[1] >= o[3] + pad or o[1] >= b[3] + pad:
            continue
        wx = min(b[2], o[2] + pad) - max(b[0], o[0] - pad)
        wy = min(b[3], o[3] + pad) - max(b[1], o[1] - pad)
        if wx > 0.05 and wy > 0.05:
            total += wx * wy + 2.0 * _overlap(b, o)
    return total


def _separate_wd_from_lights(items, ctx) -> None:
    """照明を横切る作動距離の寸法線を、照明の外側へ移す。"""
    from . import scene as S

    by_name = {it.name: it for it in items}
    lights = [it for it in items if isinstance(it, S.Pic) and it.name.endswith("_照明")]
    for cam in ctx.layout.cameras:
        owner = f"{ctx.P}{cam.id}_WD"
        main = by_name.get(f"{owner}_寸法線1")
        label = by_name.get(f"{owner}_寸法値1")
        exts = [by_name.get(f"{owner}_寸法線{i}") for i in (2, 3)]
        if not isinstance(main, S.Line) or not isinstance(label, S.Text):
            continue
        if not all(isinstance(e, S.Line) for e in exts):
            continue
        horizontal = abs(main.y2 - main.y1) < 0.5 and abs(main.x2 - main.x1) > 0.5
        vertical = abs(main.x2 - main.x1) < 0.5 and abs(main.y2 - main.y1) > 0.5
        if not (horizontal or vertical):
            continue

        def n(x, y):
            return y if horizontal else x

        m = n(main.x1, main.y1)
        outer = [abs(n(e.x1, e.y1) - m) < abs(n(e.x2, e.y2) - m) for e in exts]
        dirs = [
            m - (n(e.x2, e.y2) if first else n(e.x1, e.y1))
            for e, first in zip(exts, outer)
        ]
        direction = max(dirs, key=abs)
        if abs(direction) < 0.5:
            continue
        sign = 1.0 if direction > 0 else -1.0
        mb = S._item_box(main)
        lb = S._item_box(label)

        def crosses(a, b, pad=2.0):
            return (a[0] < b[2] + pad and b[0] < a[2] + pad
                    and a[1] < b[3] + pad and b[1] < a[3] + pad)

        hit = [S._item_box(l) for l in lights
               if crosses(mb, S._item_box(l)) or crosses(lb, S._item_box(l))]
        if not hit:
            continue

        # 寸法線と寸法値の両方を、照明から離れた外側に置く。
        boxes = [S._item_box(l) for l in lights]
        relevant = []
        for b in boxes:
            if horizontal:
                common = min(mb[2], b[2]) - max(mb[0], b[0])
            else:
                common = min(mb[3], b[3]) - max(mb[1], b[1])
            if common > 0 and _distance(mb, b) < 30.0:
                relevant.append(b)
        if not relevant:
            relevant = hit
        if horizontal:
            edge = min(b[1] for b in relevant) if sign < 0 else max(b[3] for b in relevant)
        else:
            edge = min(b[0] for b in relevant) if sign < 0 else max(b[2] for b in relevant)
        target = edge + sign * 5.0
        shift = target - m
        if shift * sign <= 0 or abs(shift) > 60.0:
            continue
        dx, dy = (0.0, shift) if horizontal else (shift, 0.0)
        S._nudge_items([main], dx, dy)
        for e, first in zip(exts, outer):
            if horizontal:
                if first:
                    e.y1 += dy
                else:
                    e.y2 += dy
            else:
                if first:
                    e.x1 += dx
                else:
                    e.x2 += dx

        anchor = S._item_box(main)
        obstacles = _annotation_obstacles(label, items)
        best = None
        for x, y, _ in _annotation_candidates(label, anchor):
            b = (x, y, x + lb[2] - lb[0], y + lb[3] - lb[1])
            if _distance(b, anchor) > 12.0:
                continue
            # 寸法値は寸法線の外側を優先する。
            center = n((b[0] + b[2]) / 2, (b[1] + b[3]) / 2)
            value = 12.0 * _clearance_penalty(b, obstacles) + 0.3 * _distance(b, anchor)
            if (center - target) * sign < 0:
                value += 4.0
            value += 0.05 * abs(((b[0] + b[2]) / 2) - ((anchor[0] + anchor[2]) / 2))
            value += 0.05 * abs(((b[1] + b[3]) / 2) - ((anchor[1] + anchor[3]) / 2))
            if best is None or value < best[0]:
                best = (value, x, y)
        if best is not None:
            _move_text_to(label, best[1], best[2])
        else:
            S._nudge_items([label], dx, dy)


def _separate_front_annotations(items, ctx) -> None:
    """下端に出る文字を図の内側へ移し、密集した照明周辺の文字の間隔を広げる。"""
    from . import scene as S

    texts = [it for it in items if isinstance(it, S.Text) and it.kind in ("dim", "label")]
    body = [S._item_box(it) for it in items if isinstance(it, (S.Pic, S.Box))]
    if not body:
        return
    body_bottom = max(b[3] for b in body)
    multiple_lights = sum(1 for it in items if isinstance(it, S.Pic) and it.name.endswith("_照明")) > 1

    for _ in range(2):
        for label in sorted(texts, key=lambda t: -S._item_box(t)[3]):
            anchor = _anchor(label, items)
            if anchor is None:
                continue
            others = [it for it in items if it is not label]
            current = S._item_box(label)
            line_bottoms = [S._item_box(it)[3] for it in others if isinstance(it, S.Line)]
            lower = max([body_bottom, *line_bottoms])
            protrudes = current[3] > lower + 0.5
            crowded = False
            if multiple_lights:
                # 照明の周囲にある文字だけ、より広い間隔を確認する。
                light_boxes = [S._item_box(it) for it in items
                               if isinstance(it, S.Pic) and it.name.endswith("_照明")]
                near_light = any(_distance(current, b) < 35.0 for b in light_boxes)
                if near_light:
                    obstacles = _annotation_obstacles(label, others)
                    crowded = _clearance_penalty(current, obstacles) > 0.5
            if not protrudes and not crowded:
                continue
            obstacles = _annotation_obstacles(label, others)
            base_u = S._ra_union(S._ra_boxes(others))
            old_u = S._ra_union([base_u, current])

            def cost(b, horizontal=False):
                u = S._ra_union([base_u, b])
                value = 15.0 * _clearance_penalty(b, obstacles)
                value += 5.0 * max(0.0, b[3] - lower)
                value += 2.0 * max(0.0, (u[2] - u[0]) - (old_u[2] - old_u[0]))
                value += 2.0 * max(0.0, old_u[1] - u[1])
                value += 0.45 * _distance(b, anchor)
                value += 0.04 * math.hypot(b[0] - current[0], b[1] - current[1])
                if horizontal:
                    value += 2.0
                return value

            best_cost = cost(current)
            best = None
            limit = 24.0 if label.kind == "dim" else 36.0
            limit = max(limit, _distance(current, anchor))
            for x, y, horizontal in _annotation_candidates(
                    label, anchor, allow_horizontal=label.kind == "dim" and protrudes):
                w, h = (label.w, label.h) if horizontal else (
                    current[2] - current[0], current[3] - current[1])
                b = (x, y, x + w, y + h)
                if _distance(b, anchor) > limit:
                    continue
                value = cost(b, horizontal)
                if value < best_cost - 1.0:
                    if any(_overlap(b, o) > 0 for o, _ in obstacles):
                        continue
                    best_cost = value
                    best = (x, y, horizontal)
            if best is not None:
                if best[2]:
                    label.rot = 0.0
                _move_text_to(label, best[0], best[1])



def _restore_dimension_proximity(items, ctx) -> None:
    """離れた寸法値を寸法線の近くへ戻し、その場所の文字は別の空きへ移す。"""
    from . import scene as S

    texts = [it for it in items if isinstance(it, S.Text) and it.kind in ("dim", "label")]

    def free(label, b):
        return _clearance_penalty(b, _annotation_obstacles(label, items)) <= 0.5

    def size(label):
        b = S._item_box(label)
        return b[2] - b[0], b[3] - b[1]

    for label in texts:
        if label.kind != "dim":
            continue
        anchor = _anchor(label, items)
        if anchor is None:
            continue
        current = S._item_box(label)
        old_distance = _distance(current, anchor)
        if old_distance <= 6.0:
            continue
        bounds = S._ra_union(S._ra_boxes(items))
        w, h = size(label)
        candidates = []
        for x, y, _ in _annotation_candidates(label, anchor):
            b = (x, y, x + w, y + h)
            d = _distance(b, anchor)
            if d > 4.0:
                continue
            if b[0] < bounds[0] or b[1] < bounds[1] or b[2] > bounds[2] or b[3] > bounds[3]:
                continue
            cx, cy = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
            ax, ay = (anchor[0] + anchor[2]) / 2, (anchor[1] + anchor[3]) / 2
            candidates.append((d + 0.1 * math.hypot(cx - ax, cy - ay), x, y, b))
        candidates.sort(key=lambda c: c[0])

        for _, x, y, b in candidates:
            conflicts = []
            blocked = False
            for other in items:
                if other is label:
                    continue
                ob = S._item_box(other)
                if ob is None:
                    continue
                if any(_overlap(b, seg) or _distance(b, seg) < 1.5 for seg in _segments(other)):
                    if isinstance(other, S.Text) and other.kind in ("dim", "label"):
                        conflicts.append(other)
                    elif not (isinstance(other, S.Line)
                              and other.name == label.name.replace("寸法値", "寸法線")):
                        blocked = True
                        break
            if blocked or len(conflicts) > 1:
                continue
            saved = [(t, t.x, t.y) for t in [label, *conflicts]]
            _move_text_to(label, x, y)
            success = free(label, S._item_box(label))
            if success and conflicts:
                other = conflicts[0]
                other_anchor = _anchor(other, items)
                success = False
                if other_anchor is not None:
                    ow, oh = size(other)
                    obstacles = _annotation_obstacles(other, items)
                    best = None
                    limit = 24.0 if other.kind == "dim" else 40.0
                    for xx, yy, _ in _annotation_candidates(other, other_anchor):
                        bb = (xx, yy, xx + ow, yy + oh)
                        d = _distance(bb, other_anchor)
                        if d > limit:
                            continue
                        if bb[0] < bounds[0] or bb[1] < bounds[1] or bb[2] > bounds[2] or bb[3] > bounds[3]:
                            continue
                        if _clearance_penalty(bb, obstacles) > 0.5:
                            continue
                        if best is None or d < best[0]:
                            best = (d, xx, yy)
                    if best is not None:
                        _move_text_to(other, best[1], best[2])
                        success = True
            if success:
                break
            for t, tx, ty in saved:
                t.x, t.y = tx, ty

def _resolve_remaining_annotations(items) -> None:
    """残っている寸法値・ラベルの重なりを、近くの空いている位置へ移して解消する。"""
    from . import scene as S

    offsets = []
    for dx in range(-36, 37, 3):
        for dy in range(-36, 37, 3):
            d = math.hypot(dx, dy)
            if 0 < d <= 36:
                offsets.append((d, float(dx), float(dy)))
    offsets.sort()

    for label in [it for it in items if isinstance(it, S.Text) and it.kind in ("dim", "label")]:
        current = S._item_box(label)
        others = [it for it in items if it is not label]
        actual = [b for it in others for b in _segments(it)]
        initial = sum(_overlap(current, b) for b in actual)
        obstacles = _annotation_obstacles(label, others)
        if initial <= 0.1:
            continue
        anchor = _anchor(label, items)
        bounds = S._ra_union(S._ra_boxes(items))
        limit = max(24.0 if label.kind == "dim" else 40.0,
                    (_distance(current, anchor) + 4.0) if anchor is not None else 0.0)

        candidates = [(d, current[0] + dx, current[1] + dy, False) for d, dx, dy in offsets]
        if anchor is not None:
            for x, y, horizontal in _annotation_candidates(label, anchor, allow_horizontal=label.kind == "dim"):
                candidates.append((math.hypot(x - current[0], y - current[1]), x, y, horizontal))

        def cost(b, distance, horizontal=False):
            value = 30.0 * sum(_overlap(b, o) for o in actual)
            value += 4.0 * _clearance_penalty(b, obstacles)
            value += distance
            outside = (max(0.0, bounds[0] - b[0]) + max(0.0, bounds[1] - b[1])
                       + max(0.0, b[2] - bounds[2]) + max(0.0, b[3] - bounds[3]))
            value += 8.0 * outside
            if anchor is not None:
                value += 0.6 * _distance(b, anchor)
            if horizontal:
                value += 3.0
            return value

        best_cost = cost(current, 0.0)
        best = None
        for distance, x, y, horizontal in candidates:
            if distance >= best_cost:
                continue
            w, h = (label.w, label.h) if horizontal else (
                current[2] - current[0], current[3] - current[1])
            b = (x, y, x + w, y + h)
            if anchor is not None and _distance(b, anchor) > limit:
                continue
            if (b[0] < bounds[0] - 0.01 or b[1] < bounds[1] - 0.01
                    or b[2] > bounds[2] + 0.01 or b[3] > bounds[3] + 0.01):
                continue
            if any(_overlap(b, o) > 0.1 for o in actual):
                continue
            value = cost(b, distance, horizontal)
            if value < best_cost - 0.5:
                best_cost = value
                best = (x, y, horizontal)
        if best is not None:
            if best[2]:
                label.rot = 0.0
            _move_text_to(label, best[0], best[1])


def _bring_top_labels_closer(items, ctx) -> None:
    """平面図のカメラ名が図から離れているときは、そのカメラの下へ近づける。"""
    from . import scene as S

    for cam in ctx.layout.cameras:
        label = next((it for it in items if isinstance(it, S.Text)
                      and it.name == f"{ctx.P}平面_{cam.id}_ラベル"), None)
        if label is None:
            continue
        parts = [
            S._item_box(it) for it in items
            if isinstance(it, (S.Pic, S.Box)) and it.name.startswith(f"{ctx.P}平面_{cam.id}_")
        ]
        if not parts:
            continue
        current = S._item_box(label)
        part = S._ra_union(parts)
        if _distance(current, part) <= 12.0:
            continue
        obstacles = _obstacle_list([it for it in items if it is not label])
        y = part[3] + 4.0
        while y < current[1]:
            b = (current[0], y, current[2], y + current[3] - current[1])
            if not any(_overlap(b, o) > 0.0 for o in obstacles):
                label.y += y - current[1]
                break
            y += 2.0


def _without_front(ctx):
    """側面図を表示しない縦型スライド。背面図と平面図を同じ縮尺で置く。"""
    from . import scene as S

    P = ctx.P
    original_area = ctx.area
    L, T, W, H = ctx.area
    H = max(1.0, H - min(BOTTOM_EXTRA_GAP, H * 0.1))
    ctx.area = (L, T, W, H)
    grid = _Grid(ctx.area)
    obstacles = [tuple(o) for o in ctx.obstacles]
    base = grid.mask(obstacles, L, T, pad=3.0, clip=True)

    def block(key, items, origin=(0.0, 0.0)):
        boxes = S._ra_boxes(items)
        if not boxes:
            return None
        u = S._ra_union(boxes)
        dx, dy = -u[0], -u[1]
        S._nudge_items(items, dx, dy)
        w, h = u[2] - u[0], u[3] - u[1]
        mask = grid.mask([(0.0, 0.0, w, h)], -grid.c, -grid.c, pad=3.0)
        return _Block(key, items, w, h, mask, (origin[0] + dx, origin[1] + dy), 1)

    def caption(items, key, text):
        u = S._ra_union(S._ra_boxes(items))
        cap = S.Text(P + "caption_" + key, text, u[0], u[1] - S.CAPTION_H - 2.0,
                     text_width(text, 9) + 6.0, S.CAPTION_H, 9, S._caption(), kind="caption")
        return [cap, *items]

    settings_blocks = _settings_blocks(ctx, block)
    info = [o for o in obstacles if (o[2] - o[0]) >= 120 and o[1] < T + H * 0.4 and o[3] > T + 10]
    info_bottom = max((o[3] for o in info), default=T)
    info_right = max((o[2] for o in info), default=L)

    def positions(b, occupied, score, limit=8):
        mx, my = grid.limits(b)
        if mx < 0 or my < 0:
            return []
        xs = list(range(0, mx + 1, 2))
        ys = list(range(0, my + 1, 2))
        if xs[-1] != mx:
            xs.append(mx)
        if ys[-1] != my:
            ys.append(my)
        candidates = []
        for y in ys:
            for x in xs:
                value = score(grid.rect(b, x, y))
                if value < 1e8:
                    candidates.append((value, x, y))
        candidates.sort(key=lambda v: v[0])
        found = []
        for _, x, y in candidates:
            m = grid.shift(b, x, y)
            if m & occupied:
                continue
            if any(abs(x - a[0]) * grid.c < 45 and abs(y - a[1]) * grid.c < 35 for a in found):
                continue
            found.append((x, y, m))
            if len(found) >= limit:
                break
        return found

    def settings_score(r):
        if info and r[0] >= info_right and r[3] <= info_bottom + 8.0:
            return (r[1] - T) * 0.5 + (r[0] - info_right) * 0.25
        return 180.0 + (r[1] - T) + 0.25 * (r[0] - L)

    def find_settings(occupied):
        if not ctx.settings:
            return []
        for sb in settings_blocks:
            found = positions(sb, occupied, settings_score, limit=1)
            if found:
                return [("settings", sb, found[0])]
        return None

    cache = {}

    def draw(s):
        if s in cache:
            return cache[s]
        top = None
        if ctx.do_top:
            tmp = S.Scene("", 0, 0, (0, 0, 0, 0), s, [])
            tx0, tx1, _ = ctx.tbox
            S._top(tmp, ctx.layout, ctx.tops, s, 0.0, 0.0,
                   TagPlacer(s * tx0 - 12.0, s * tx1 + 12.0, -5000, 5000), P)
            _clear_labels(tmp.items)
            _bring_top_labels_closer(tmp.items, ctx)
            if tmp.items:
                top = block("top", caption(tmp.items, "top", "平面図(上から)"))
        rears = []
        if ctx.do_rear and ctx.rears:
            for stacked in (False, True):
                tmp = S.Scene("", 0, 0, (0, 0, 0, 0), s, [])
                slots = []
                for t in ctx.rears:
                    lo, hi, _ = t.extent()
                    slots.append(max(s * (hi - lo), text_width(S._rear_label(t), S.REAR_LABEL_SIZE) + 4.0))
                width = max(slots) if stacked else sum(slots) + max(s * S.REAR_GAP, 8.0) * (len(slots) - 1)
                S._place_rear(tmp, ctx, s, 0.0, width, 0.0, stack=stacked)
                rears.append(block("rear", caption(tmp.items, "rear", "背面図(後ろから)"),
                                   tmp.rear_origin or (0.0, 0.0)))
                if len(ctx.rears) < 2:
                    break
        cache[s] = top, rears
        return cache[s]

    def attempt(s):
        top, rears = draw(s)
        if top is None and not rears:
            return None
        if top is not None and min(grid.limits(top)) < 0:
            return None

        def start_score(r):
            return (r[0] - L) * 0.6 + (r[1] - T) * 0.8

        for rear in (rears if rears else [None]):
            rear_positions = positions(rear, base, start_score, limit=6) if rear is not None else [None]
            for rp in rear_positions:
                occupied = base | (rp[2] if rp else 0)
                if top is None:
                    top_positions = [None]
                else:
                    rr = grid.rect(rear, rp[0], rp[1]) if rear is not None else None

                    def top_score(r, rr=rr):
                        if rr is None:
                            return start_score(r)
                        if r[0] < rr[2] - 1.0 and r[1] < rr[3] - 1.0:
                            return 1e9
                        if r[0] >= rr[2] - 1.0:
                            return abs(r[1] - rr[1]) * 1.5 + (r[0] - rr[2]) * 0.5
                        return 30.0 + abs(r[0] - rr[0]) * 0.5 + abs(r[1] - rr[3])

                    top_positions = positions(top, occupied, top_score, limit=4)
                for tp in top_positions:
                    placed_settings = find_settings(occupied | (tp[2] if tp else 0))
                    if placed_settings is not None:
                        placed = []
                        if rear is not None:
                            placed.append(("rear", rear, rp))
                        if top is not None:
                            placed.append(("top", top, tp))
                        return placed + placed_settings
        return None

    if ctx.fixed:
        result = attempt(ctx.fixed)
        chosen = (ctx.fixed, result) if result is not None else None
    else:
        result = attempt(1.0)
        chosen = (1.0, result) if result is not None else None
        if chosen is None:
            lo, hi = 0.02, 1.0
            for _ in range(10):
                mid = (lo + hi) / 2.0
                result = attempt(mid)
                if result is not None:
                    lo, chosen = mid, (mid, result)
                else:
                    hi = mid
                if hi - lo < 0.004:
                    break
    if chosen is None:
        return None

    s, placed = chosen
    sc = ctx.new_scene(s, "stack")
    sc.area = original_area
    for key, b, pos in placed:
        x, y = L + pos[0] * grid.c, T + pos[1] * grid.c
        S._nudge_items(b.items, x, y)
        sc.items.extend(b.items)
        if key in ("top", "rear"):
            setattr(sc, key + "_origin", (b.origin[0] + x, b.origin[1] + y))
            sc.regions[{"top": "left", "rear": "rear"}[key]] = (x, y, b.w, b.h)
    _final_spacing(sc, ctx, placed)
    return sc


def _final_spacing(sc, ctx, placed) -> None:
    """配置を決めた後、縮尺を変えずに、線や別の図に接している文字の間隔を広げる。"""
    from . import scene as S

    L, T, W, H = ctx.area
    R, B = L + W, T + H
    template = [tuple(o) for o in ctx.obstacles]

    def inside(b):
        return (b[0] >= L - 0.01 and b[1] >= T - 0.01 and b[2] <= R + 0.01 and b[3] <= B + 0.01
                and not any(_overlap(b, o) > 0 for o in template))

    # 背面図のカメラ名と、その下の平面図の見出しが近いときは、平面図を少し下げる。
    blocks = {key: b for key, b, _ in placed}
    rear, top = blocks.get("rear"), blocks.get("top")
    if rear is not None and top is not None:
        rb = S._ra_union(S._ra_boxes(rear.items))
        tb = S._ra_union(S._ra_boxes(top.items))
        gap = tb[1] - rb[3]
        if rb[0] < tb[2] and tb[0] < rb[2] and 0 <= gap < 5.0:
            dy = 5.0 - gap
            moved = (tb[0], tb[1] + dy, tb[2], tb[3] + dy)
            others = [it for it in sc.items if all(it is not t for t in top.items)]
            if inside(moved) and not any(
                _overlap(moved, seg, pad=2.0) > 0 for it in others for seg in _segments(it)
            ):
                S._nudge_items(top.items, 0.0, dy)
                if sc.top_origin is not None:
                    sc.top_origin = (sc.top_origin[0], sc.top_origin[1] + dy)
                x, y, w, h = sc.regions["left"]
                sc.regions["left"] = (x, y + dy, w, h)

    offsets = []
    for dx in range(-24, 25, 2):
        for dy in range(-24, 25, 2):
            d = math.hypot(dx, dy)
            if 0 < d <= 24:
                offsets.append((d, float(dx), float(dy)))
    offsets.sort()

    for key, blk, _ in placed:
        if key == "settings":
            continue
        for label in [it for it in blk.items if isinstance(it, S.Text) and it.kind in ("dim", "label")]:
            current = S._item_box(label)
            own = label.name.replace("寸法値", "寸法線") if label.kind == "dim" and "寸法値" in label.name else None
            lines = [it for it in blk.items if isinstance(it, S.Line) and it.name != own]

            def line_gap(b):
                return min(( _distance(b, seg) for ln in lines for seg in _segments(ln)), default=100.0)

            if line_gap(current) >= 1.0:
                continue
            anchor = _anchor(label, blk.items)
            if anchor is None:
                continue
            nearby = []
            for it in sc.items:
                if it is label:
                    continue
                ob = S._item_box(it)
                if ob is None:
                    continue
                if _distance(current, ob) > 28.0:
                    continue
                for seg in _segments(it):
                    nearby.append((it, seg))

            def penalty(b):
                value = 0.0
                for it, seg in nearby:
                    d = _distance(b, seg)
                    if isinstance(it, S.Line):
                        want = 1.0 if it.name == own else 2.0
                    elif isinstance(it, S.Text):
                        want = 2.5
                    else:
                        want = 1.0
                    if d < want:
                        value += (want - d) * 4.0
                    value += 20.0 * _overlap(b, seg)
                return value

            initial = penalty(current)
            best_cost = initial
            best = None
            limit = max(18.0 if label.kind == "dim" else 36.0, _distance(current, anchor) + 2.0)
            for d, dx, dy in offsets:
                if d >= best_cost:
                    break
                b = (current[0] + dx, current[1] + dy, current[2] + dx, current[3] + dy)
                if _distance(b, anchor) > limit or not inside(b):
                    continue
                if any(_overlap(b, seg) > 0.1 for _, seg in nearby):
                    continue
                value = penalty(b) + d + 0.3 * max(0.0, _distance(b, anchor) - _distance(current, anchor))
                if value < best_cost - 0.5:
                    best_cost = value
                    best = (dx, dy)
            if best is not None:
                label.x += best[0]
                label.y += best[1]
            if _crosses_lines(label, blk.items):
                _relocate_crossed_label(sc, ctx, blk, label, inside)

    # 移動後の文字も含めて、各図の範囲を更新する。
    for key, blk, _ in placed:
        if key not in ("front", "top", "rear"):
            continue
        region = {"front": "front", "top": "left", "rear": "rear"}[key]
        x, y, w, h = sc.regions[region]
        u = S._ra_union([(x, y, x + w, y + h), *S._ra_boxes(blk.items)])
        sc.regions[region] = (u[0], u[1], u[2] - u[0], u[3] - u[1])

def _crosses_lines(label, items) -> bool:
    from . import scene as S

    b = S._item_box(label)
    b = (b[0] + 0.3, b[1] + 0.3, b[2] - 0.3, b[3] - 0.3)
    for it in items:
        if isinstance(it, S.Line):
            for seg in _segments(it):
                if _distance(b, seg) <= 0.0:
                    return True
    return False


def _relocate_crossed_label(sc, ctx, blk, label, inside) -> None:
    """線が文字を横切る場合は、より広い範囲から空き位置を探す。"""
    from . import scene as S

    anchor = _anchor(label, blk.items)
    if anchor is None:
        return
    obstacles = []
    for it in sc.items:
        if it is label:
            continue
        for seg in _segments(it):
            obstacles.append((it, seg))

    def clear(b, ignore=None, gap=1.5):
        if not inside(b):
            return False
        for it, seg in obstacles:
            if it is ignore:
                continue
            if (b[0] > seg[2] + gap or seg[0] > b[2] + gap
                    or b[1] > seg[3] + gap or seg[1] > b[3] + gap):
                continue
            if _distance(b, seg) < gap:
                return False
        return True

    def candidates(text, target, radius):
        cur = S._item_box(text)
        out = []
        variants = [(cur[2] - cur[0], cur[3] - cur[1], False)]
        if text.kind == "dim" and abs(text.rot % 180.0) > 1.0:
            variants.append((text.w, text.h, True))
        for w, h, horizontal in variants:
            cx, cy = (cur[0] + cur[2]) / 2, (cur[1] + cur[3]) / 2
            step = 2.0
            n = int(radius / step)
            for i in range(-n, n + 1):
                for j in range(-n, n + 1):
                    dx, dy = i * step, j * step
                    d = math.hypot(dx, dy)
                    if d > radius:
                        continue
                    b = (cx + dx - w / 2, cy + dy - h / 2, cx + dx + w / 2, cy + dy + h / 2)
                    dist = _distance(b, target)
                    if dist > (20.0 if text.kind == "dim" else 65.0):
                        continue
                    out.append((d + 1.5 * dist + (3.0 if horizontal else 0.0), b, horizontal))
        out.sort(key=lambda c: c[0])
        return out

    radius = 40.0 if label.kind == "dim" else 60.0
    options = candidates(label, anchor, radius)
    for _, b, horizontal in options:
        if clear(b):
            if horizontal:
                label.rot = 0.0
            _move_text_to(label, b[0], b[1])
            return

    # 空いている位置がなければ、近くの文字を一つ動かして場所を作る。
    tried = 0
    for _, b, horizontal in options:
        if not inside(b):
            continue
        blocking = []
        hard = False
        for it, seg in obstacles:
            if (b[0] > seg[2] + 1.5 or seg[0] > b[2] + 1.5
                    or b[1] > seg[3] + 1.5 or seg[1] > b[3] + 1.5):
                continue
            if _distance(b, seg) < 1.5:
                if isinstance(it, S.Text) and it.kind in ("dim", "label") and any(it is x for x in blk.items):
                    if not any(it is x for x in blocking):
                        blocking.append(it)
                else:
                    hard = True
                    break
        if hard or len(blocking) != 1:
            continue
        tried += 1
        if tried > 30:
            break
        other = blocking[0]
        other_anchor = _anchor(other, blk.items)
        if other_anchor is None:
            continue
        saved = (label.x, label.y, label.rot, other.x, other.y, other.rot)
        if horizontal:
            label.rot = 0.0
        _move_text_to(label, b[0], b[1])
        lb = S._item_box(label)
        for _, ob, oh in candidates(other, other_anchor, 24.0):
            if _distance(ob, lb) < 2.0 or not inside(ob):
                continue
            free = True
            for it, seg in obstacles:
                if it is other:
                    continue
                if (ob[0] > seg[2] + 1.5 or seg[0] > ob[2] + 1.5
                        or ob[1] > seg[3] + 1.5 or seg[1] > ob[3] + 1.5):
                    continue
                if _distance(ob, seg) < 1.5:
                    free = False
                    break
            if free:
                if oh:
                    other.rot = 0.0
                _move_text_to(other, ob[0], ob[1])
                return
        label.x, label.y, label.rot, other.x, other.y, other.rot = saved
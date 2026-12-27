"""縦型の直角配置。側面図と同じ縮尺で、背面図・平面図を空き領域に置く。"""

from __future__ import annotations

import math
from copy import copy
from dataclasses import dataclass, replace

from .labels import TagPlacer, text_width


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
    P = ctx.P
    L, T, W, H = ctx.area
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
        _clear_labels(tmp.items)
        _compact_front(tmp.items, ctx)
        result["front"] = block("front", caption(tmp.items, "front", "正面図(横から)"), rectangle=False)

        if ctx.do_top:
            tmp = S.Scene("", 0, 0, (0, 0, 0, 0), s, [])
            tx0, tx1, _ = ctx.tbox
            S._top(tmp, ctx.layout, ctx.tops, s, 0.0, 0.0,
                   TagPlacer(s * tx0 - 12.0, s * tx1 + 12.0, -5000, 5000), P)
            _clear_labels(tmp.items)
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
                if not (m & base):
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
    for key, b, pos in placed:
        x, y = L + pos[0] * grid.c, T + pos[1] * grid.c
        S._nudge_items(b.items, x, y)
        sc.items.extend(b.items)
        if key in ("front", "top", "rear"):
            setattr(sc, key + "_origin", (b.origin[0] + x, b.origin[1] + y))
            sc.regions[{"front": "front", "top": "left", "rear": "rear"}[key]] = (x, y, b.w, b.h)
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

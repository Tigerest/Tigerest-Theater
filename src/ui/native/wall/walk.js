.pragma library

// The arrow keys over a whole page: from what has the focus to the nearest thing that takes it, that
// way. An item may say with walkRect which part of it counts (the wall lies under its own top), and with
// walkFrom where one leaves it from (the card that has the focus).

function rectOf(item, page, leaving) {
    const own = leaving && item.walkFrom || item.walkRect;
    return own ? item.mapToItem(page, own.x, own.y, own.width, own.height) : item.mapToItem(page, 0, 0, item.width, item.height);
}
function scrollerOf(item, page) {
    for (let one = item.parent; one && one !== page; one = one.parent) if (one.contentY !== undefined && one.jumpTo) return one;
    return null;
}
function collect(item, from, list) {
    const children = item.children;
    for (let at = 0; at < children.length; ++at) {
        const one = children[at];
        if (!one.visible || !one.enabled || one.opacity < .05) continue;
        if (one.activeFocusOnTab && one !== from && one.width > 0) list.push(one);
        collect(one, from, list);
    }
    return list;
}
// roots: where to look. Returns the item, or null.
function next(page, roots, from, dx, dy) {
    const start = rectOf(from, page, true), home = scrollerOf(from, page), all = [];
    for (const root of roots) if (root && root.visible && root.enabled) { if (root.activeFocusOnTab && root !== from) all.push(root); collect(root, from, all); }
    let best = null, least = 1e9;
    for (const one of all) {
        const rect = rectOf(one, page);
        // What is scrolled out of sight is only reached from inside its own list.
        if (scrollerOf(one, page) !== home || !home) {
            const x = rect.x + rect.width / 2, y = rect.y + rect.height / 2;
            if (x < 0 || y < 0 || x > page.width || y > page.height) continue;
        }
        let along, aside, off;
        if (dx) {
            along = dx > 0 ? rect.x - (start.x + start.width) : start.x - (rect.x + rect.width);
            aside = Math.max(0, rect.y - (start.y + start.height), start.y - (rect.y + rect.height));
            off = Math.abs(rect.y + rect.height / 2 - start.y - start.height / 2);
            if (aside > 24) continue;
        } else {
            along = dy > 0 ? rect.y - (start.y + start.height) : start.y - (rect.y + rect.height);
            aside = Math.max(0, rect.x - (start.x + start.width), start.x - (rect.x + rect.width));
            off = Math.abs(rect.x + rect.width / 2 - start.x - start.width / 2);
        }
        if (along < -6) continue;
        const far = Math.max(0, along) + aside * 1.6 + Math.min(off, 400) * .08;
        if (far < least) { least = far; best = one; }
    }
    return best;
}

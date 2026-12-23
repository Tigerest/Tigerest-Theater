.pragma library
// Between two texts that differ only in their numbers: "35 集未看" on its way to "34 集未看". Others change at once.
const numbers = /\d+/g;
function alike(from, to) { return from !== to && from.length > 0 && from.replace(numbers, "#") === to.replace(numbers, "#") }
function between(from, to, share) {
    if (share >= 1 || !alike(from, to)) return to;
    const goals = to.match(numbers) || [];
    let at = 0;
    return from.replace(numbers, one => {
        const goal = goals[at++];
        // A clock (10:42) and other numbers with a leading zero keep their width.
        const now = String(Math.round(Number(one) + (Number(goal) - Number(one)) * share));
        return goal.length > 1 && goal[0] === "0" ? now.padStart(goal.length, "0") : now;
    });
}
// About how wide a text is, in sizes of its font.
function wide(text) {
    let sum = 0;
    for (let at = 0; at < text.length; ++at) { const code = text.charCodeAt(at); sum += code > 0x2e7f ? 1.035 : code >= 65 && code <= 90 ? .7 : .56 }
    return sum;
}
// The part of a wave that belongs to one of its members: 0 before its turn, 1 when it has arrived.
function turn(ms, order, step, long) {
    const t = Math.max(0, Math.min(1, (ms - order * step) / long)), left = 1 - t;
    return 1 - left * left * left * left;
}

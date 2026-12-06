.pragma library

// Instant (<0.1ms) safe pure-JS math evaluator (recursive-descent, no eval()).
// Supports Brazilian/European decimal commas (e.g. "131072 * 1,25" -> "163840"),
// standard & scientific arithmetic, hex/bin/oct literals, constants, and functions.

const CONSTANTS = {
    pi: Math.PI,
    e: Math.E,
    tau: Math.PI * 2,
    phi: (1 + Math.sqrt(5)) / 2,
};

const FUNCTIONS = {
    sqrt: (x) => Math.sqrt(x),
    cbrt: (x) => Math.cbrt(x),
    abs: (x) => Math.abs(x),
    sin: (x) => Math.sin(x),
    cos: (x) => Math.cos(x),
    tan: (x) => Math.tan(x),
    asin: (x) => Math.asin(x),
    acos: (x) => Math.acos(x),
    atan: (x) => Math.atan(x),
    ln: (x) => Math.log(x),
    log: (x) => Math.log10(x),
    log10: (x) => Math.log10(x),
    log2: (x) => Math.log2(x),
    exp: (x) => Math.exp(x),
    floor: (x) => Math.floor(x),
    ceil: (x) => Math.ceil(x),
    round: (x) => Math.round(x),
    min: (...args) => (args.length ? Math.min(...args) : NaN),
    max: (...args) => (args.length ? Math.max(...args) : NaN),
    pow: (a, b) => Math.pow(a, b),
};

function normalizeCommas(expr) {
    // Convert decimal commas (digits,digits) to dots when NOT inside multi-arg function calls.
    // E.g. "131072 * 1,25" -> "131072 * 1.25", while "pow(2, 16)" stays "pow(2, 16)".
    let out = "";
    const fnStack = [];
    let prevIdent = "";
    for (let i = 0; i < expr.length; i++) {
        const ch = expr[i];
        if (/[A-Za-z_]/.test(ch)) {
            prevIdent += ch;
            out += ch;
            continue;
        }
        if (ch === "(") {
            const isMultiArgFn = prevIdent.length > 0 && (prevIdent.toLowerCase() === "min" || prevIdent.toLowerCase() === "max" || prevIdent.toLowerCase() === "pow");
            fnStack.push(isMultiArgFn);
            prevIdent = "";
            out += ch;
            continue;
        }
        if (ch === ")") {
            if (fnStack.length > 0) fnStack.pop();
            prevIdent = "";
            out += ch;
            continue;
        }
        if (ch === ",") {
            const inMultiArg = fnStack.length > 0 && fnStack[fnStack.length - 1];
            const prevIsDigit = i > 0 && /\d/.test(expr[i - 1]);
            const nextIsDigit = i + 1 < expr.length && /\d/.test(expr[i + 1]);
            if (!inMultiArg && prevIsDigit && nextIsDigit) {
                out += ".";
            } else {
                out += ch;
            }
            prevIdent = "";
            continue;
        }
        if (ch !== " " && ch !== "\t") {
            prevIdent = "";
        }
        out += ch;
    }
    return out;
}

function normalizeForQalc(raw) {
    if (!raw || typeof raw !== "string") return "";
    let s = raw.trim()
        .replace(/×/g, "*")
        .replace(/÷/g, "/")
        .replace(/[−–—]/g, "-")
        .replace(/π/g, "pi");
    return normalizeCommas(s);
}

function tokenize(input) {
    const s = input
        .replace(/×/g, "*")
        .replace(/÷/g, "/")
        .replace(/[−–—]/g, "-")
        .replace(/√/g, "sqrt")
        .replace(/π/g, "pi");
    const norm = normalizeCommas(s);
    const tokens = [];
    let i = 0;
    const n = norm.length;

    while (i < n) {
        const ch = norm[i];
        if (/\s/.test(ch)) {
            i++;
            continue;
        }
        // Hex / Bin / Oct integer literals
        if (ch === "0" && i + 1 < n && /[xXbBoO]/.test(norm[i + 1])) {
            const prefix = norm[i + 1].toLowerCase();
            const start = i + 2;
            let end = start;
            const rx = prefix === "x" ? /[0-9a-fA-F]/ : (prefix === "b" ? /[01]/ : /[0-7]/);
            while (end < n && rx.test(norm[end])) end++;
            if (end === start) return null;
            const radix = prefix === "x" ? 16 : (prefix === "b" ? 2 : 8);
            tokens.push({ type: "num", value: parseInt(norm.slice(start, end), radix) });
            i = end;
            continue;
        }
        // Decimal / scientific number
        if (/\d/.test(ch) || (ch === "." && i + 1 < n && /\d/.test(norm[i + 1]))) {
            let end = i;
            let seenDot = false;
            while (end < n) {
                const c = norm[end];
                if (/\d/.test(c)) {
                    end++;
                } else if (c === "." && !seenDot) {
                    seenDot = true;
                    end++;
                } else if (c === "_" && end + 1 < n && /\d/.test(norm[end + 1])) {
                    end++;
                } else {
                    break;
                }
            }
            if (end < n && (norm[end] === "e" || norm[end] === "E")) {
                let expEnd = end + 1;
                if (expEnd < n && (norm[expEnd] === "+" || norm[expEnd] === "-")) expEnd++;
                const digitsStart = expEnd;
                while (expEnd < n && /\d/.test(norm[expEnd])) expEnd++;
                if (expEnd > digitsStart) end = expEnd;
            }
            const num = Number(norm.slice(i, end).replace(/_/g, ""));
            if (!Number.isFinite(num)) return null;
            tokens.push({ type: "num", value: num });
            i = end;
            continue;
        }
        // Identifier (constant or function)
        if (/[A-Za-z_]/.test(ch)) {
            let end = i;
            while (end < n && /[A-Za-z0-9_]/.test(norm[end])) end++;
            const ident = norm.slice(i, end).toLowerCase();
            if (!(ident in CONSTANTS) && !(ident in FUNCTIONS)) return null;
            tokens.push({ type: "ident", value: ident });
            i = end;
            continue;
        }
        // Power **
        if (ch === "*" && i + 1 < n && norm[i + 1] === "*") {
            tokens.push({ type: "op", value: "^" });
            i += 2;
            continue;
        }
        if ("+-*/^%(),".indexOf(ch) !== -1) {
            tokens.push({ type: "op", value: ch });
            i++;
            continue;
        }
        // Unknown character (e.g. unit text, currency, etc.) -> fall back to qalc
        return null;
    }

    if (tokens.length === 0) return null;

    // Insert implicit multiplication: e.g. 2(3+4), (2)(3), 2pi, 3sqrt(4)
    const out = [];
    for (let k = 0; k < tokens.length; k++) {
        const cur = tokens[k];
        if (out.length > 0) {
            const prev = out[out.length - 1];
            const prevVal = prev.type === "num"
                || (prev.type === "op" && (prev.value === ")" || prev.value === "%"))
                || (prev.type === "ident" && (prev.value in CONSTANTS));
            const curStartsVal = cur.type === "ident"
                || (cur.type === "op" && cur.value === "(");
            if (prevVal && curStartsVal) {
                out.push({ type: "op", value: "*" });
            }
        }
        out.push(cur);
    }
    return out;
}

function formatNumber(val) {
    if (typeof val !== "number" || !Number.isFinite(val)) return null;
    if (Object.is(val, -0) || Math.abs(val) === 0) return "0";
    // Strip IEEE-754 precision artifacts (e.g. 0.1 + 0.2 -> 0.3)
    const rounded = Number(val.toPrecision(12));
    if (Math.abs(rounded) >= 1e15 || (Math.abs(rounded) > 0 && Math.abs(rounded) < 1e-9)) {
        return rounded.toExponential(8).replace(/\.?0+e/, "e");
    }
    return String(rounded);
}

function evaluate(raw, requireOperator) {
    if (!raw || typeof raw !== "string") return null;
    const trimmed = raw.trim();
    if (!trimmed) return null;

    const tokens = tokenize(trimmed);
    if (!tokens) return null;

    // In search bar without explicit '=' prefix, skip bare plain numbers like "2026"
    // unless an operator, function, constant, hex/bin, or parentheses are present.
    if (requireOperator) {
        const hasCalc = tokens.length > 1 || tokens[0].type !== "num" || /^0[xXbBoO]/.test(trimmed);
        if (!hasCalc) return null;
    }

    let pos = 0;
    function peek() { return pos < tokens.length ? tokens[pos] : null; }
    function next() { return tokens[pos++]; }

    function parseAddSub() {
        let left = parseMulDiv();
        if (left === null) return null;
        while (true) {
            const t = peek();
            if (t && t.type === "op" && (t.value === "+" || t.value === "-")) {
                next();
                const right = parseMulDiv();
                if (right === null) return null;
                left = t.value === "+" ? left + right : left - right;
            } else {
                break;
            }
        }
        return left;
    }

    function parseMulDiv() {
        let left = parsePower();
        if (left === null) return null;
        while (true) {
            const t = peek();
            if (t && t.type === "op" && (t.value === "*" || t.value === "/")) {
                next();
                const right = parsePower();
                if (right === null) return null;
                left = t.value === "*" ? left * right : left / right;
            } else if (t && t.type === "op" && t.value === "%") {
                // Binary modulo if followed by a value, otherwise postfix percent (/100)
                const after = pos + 1 < tokens.length ? tokens[pos + 1] : null;
                const isBinaryMod = after && (after.type === "num" || after.type === "ident" || (after.type === "op" && after.value === "("));
                next();
                if (isBinaryMod) {
                    const right = parsePower();
                    if (right === null) return null;
                    left = left % right;
                } else {
                    left = left / 100;
                }
            } else {
                break;
            }
        }
        return left;
    }

    function parsePower() {
        let base = parseUnary();
        if (base === null) return null;
        const t = peek();
        if (t && t.type === "op" && t.value === "^") {
            next();
            const exp = parsePower(); // right-associative
            if (exp === null) return null;
            return Math.pow(base, exp);
        }
        return base;
    }

    function parseUnary() {
        const t = peek();
        if (t && t.type === "op" && (t.value === "+" || t.value === "-")) {
            next();
            const v = parseUnary();
            if (v === null) return null;
            return t.value === "-" ? -v : v;
        }
        return parsePostfix();
    }

    function parsePostfix() {
        let val = parsePrimary();
        if (val === null) return null;
        while (true) {
            const t = peek();
            const after = pos + 1 < tokens.length ? tokens[pos + 1] : null;
            const followedByValue = after && (after.type === "num" || after.type === "ident" || (after.type === "op" && after.value === "("));
            if (t && t.type === "op" && t.value === "%" && !followedByValue) {
                next();
                val = val / 100;
            } else {
                break;
            }
        }
        return val;
    }

    function parsePrimary() {
        const t = peek();
        if (!t) return null;
        if (t.type === "num") {
            next();
            return t.value;
        }
        if (t.type === "ident") {
            next();
            if (t.value in CONSTANTS) {
                return CONSTANTS[t.value];
            }
            if (t.value in FUNCTIONS) {
                const lp = peek();
                if (lp && lp.type === "op" && lp.value === "(") {
                    next();
                    const args = [];
                    if (!(peek() && peek().type === "op" && peek().value === ")")) {
                        while (true) {
                            const arg = parseAddSub();
                            if (arg === null) return null;
                            args.push(arg);
                            if (peek() && peek().type === "op" && peek().value === ",") {
                                next();
                            } else {
                                break;
                            }
                        }
                    }
                    const rp = peek();
                    if (!rp || rp.type !== "op" || rp.value !== ")") return null;
                    next();
                    return FUNCTIONS[t.value](...args);
                }
                // Allow shorthand like "sqrt 16"
                const arg = parseUnary();
                if (arg === null) return null;
                return FUNCTIONS[t.value](arg);
            }
            return null;
        }
        if (t.type === "op" && t.value === "(") {
            next();
            const val = parseAddSub();
            if (val === null) return null;
            const rp = peek();
            if (!rp || rp.type !== "op" || rp.value !== ")") return null;
            next();
            return val;
        }
        return null;
    }

    const res = parseAddSub();
    if (res === null || pos !== tokens.length) return null;
    return formatNumber(res);
}

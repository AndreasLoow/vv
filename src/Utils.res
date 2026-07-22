@scope("window") @val external alert: string => unit = "alert"

let joinNonEmpty = (join, ss) =>
 ss ->Array.filter((s) => s != "") ->Array.join(join)

let reduce0 = (f, xs) => {
 let xs = Array.copy(xs)
 let hd = Array.shift(xs)
 Js.Array.reduce(f, Option.getOrThrow(hd), xs)
}

// insert y between all elements of x, generalization of joinWith
let intersperse = (y, xs) => {
 let last = Array.length(xs) - 1
 Js.Array.concatMany(Js.Array.mapi((x, i) => i == last ? [x] : [x, y], xs), [])
}

let unions = (xs) =>
 Js.Array.reduce(Belt.Set.String.union, Belt.Set.String.empty, xs)

let sum = (xs) =>
 Js.Array.reduce((x, y) => x + y, 0, xs)

let option_forEach = (opt, f) =>
 switch (opt) {
 | None => ()
 | Some(x) => f(x)
 }

// Some JS mk_ functions/interop...

let mk_Some = (x) => Some(x)
let mk_None = None

function check(h, expected) {
  if (JSON.stringify(h.getSetCookie()) !== JSON.stringify(expected)) throw Error("Set-Cookie mismatch")
}
const a = "first=1; Expires=Tue, 19 Jan 2038 03:14:07 GMT; HttpOnly"
const b = "second=2; Path=/; Secure"
const h = new Headers()
check(h, [])
h.append("Set-Cookie", a)
h.append("set-cookie", b)
h.getSetCookie().pop()
check(h, [a, b])
const copy = new Headers(h)
h.set("SET-COOKIE", b)
check(h, [b])
h.delete("Set-cookie")
check(h, [])
check(copy, [a, b])
check(new Response(null, {headers:copy}).headers, [a,b])
console.log("PASS Set-Cookie")
check(new Headers([...copy]), [a, b])

// Host resolution and the Default Mock on the wire: requests with real
// Host headers and request targets, sent over raw connections on the plain
// port and on the TLS port. The TLS client sends `localhost` by SNI, which
// names neither Mock: the Host header chooses the Mock on both ports.

///|
async test "requests reach the Mock whose Hosts include their Host, whatever its case, port or trailing dot, and an absolute-form target's authority wins over the Host header" {
  let _ = on_both_ports(files=two_mocks(default=true), (smock, over) => {
    inspect(
      exchange_each(smock, over, [
        "GET /x HTTP/1.1\r\nHost: users.example.com\r\n\r\n", "GET /x HTTP/1.1\r\nHost: ORDERS.Example.com.:8080\r\n\r\n",
        "GET /x HTTP/1.1\r\nHost: [::1]:9999\r\n\r\n", "GET /x HTTP/1.1\r\nHost: orders.example.com.\r\n\r\n",
        "GET http://orders.example.com/x HTTP/1.1\r\nHost: users.example.com\r\n\r\n",
      ]),
      content=(
        #|HTTP/1.1 200 OK
        #|Date: <now>
        #|Content-Length: 10
        #|
        #|from users
        #|---
        #|HTTP/1.1 200 OK
        #|Date: <now>
        #|Content-Length: 11
        #|
        #|from orders
        #|---
        #|HTTP/1.1 200 OK
        #|Date: <now>
        #|Content-Length: 10
        #|
        #|from users
        #|---
        #|HTTP/1.1 200 OK
        #|Date: <now>
        #|Content-Length: 11
        #|
        #|from orders
        #|---
        #|HTTP/1.1 200 OK
        #|Date: <now>
        #|Content-Length: 11
        #|
        #|from orders
      ),
    )
  })
}

// Seam 2 tests of gRPC Stubs' `json` conditions over h2c: normalised to
// smock's decoded form when the files load, so that conditions written with
// proto names and enum numbers meet the calls that send those values; and
// of the decoded body as templates and data writes read it. The set is
// fixtures/protobuf/users/users.proto, and the messages are what protoc
// encodes from the .txtpb files beside it
// (scripts/gen-protobuf-fixtures.sh), so the codec is never checked
// against itself.

///|
async test "the ticket's example: a condition with a proto name and an enum number meets a call that sends those values, and an unmatched call's Near miss shows it normalised" {
  let yaml =
    #|mocks:
    #|  - name: users
    #|    grpc: { descriptorSet: users.binpb }
    #|stubs:
    #|  - id: example
    #|    mock: users
    #|    request: { path: /users.Users/Find, body: { json: { user_id: 42, status: 1 } } }
    #|    response: { json: { id: found } }
  with_users_set(yaml, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let found = client.call("/users.Users/Find", body=users_message("query"))
      // A Query of user 42 with no status meets no Stub.
      let unmatched = client.call(
        "/users.Users/Find",
        body=users_message("ratio-9-99"),
      )
      inspect("\{found.status()} \{unmatched.status()}", content="0 12")
      inspect(
        smock.bodies(),
        content=(
          #|"example": {"userId":42,"status":"ACTIVE","ratio":0.1,"token":"+/8=","labels":{"7":"seven"},"history":["ACTIVE","SUSPENDED"],"profile":{"displayName":"Tom","scores":{"math_score":90}},"friends":[{"displayName":"Ann","scores":{}}]}
          #|null: {"userId":42,"status":"STATUS_UNSPECIFIED","ratio":9.99,"token":"","labels":{},"history":[],"friends":[]}
        ),
      )
      let (_, journal) = smock.journal()
      guard journal
        is Object({ "entries": [_, Object({ "nearMiss": near_miss, .. })], .. }) else {
        fail("not two entries: \{journal.stringify()}")
      }
      inspect(
        near_miss.stringify(),
        content=(
          #|{"stub":"example","stubSource":"file","failed":[{"condition":"body","expected":{"json":{"userId":42,"status":"ACTIVE"}},"actual":["{\"userId\":42,\"status\":\"STATUS_UNSPECIFIED\",\"ratio\":9.99,\"token\":\"\",\"labels\":{},\"history\":[],\"friends\":[]}"]}]}
        ),
      )
    })
  })
}

///|
async test "templates, find, $each, Variables and data writes read the decoded body, so they see JSON names only" {
  let yaml =
    #|mocks:
    #|  - name: users
    #|    grpc: { descriptorSet: users.binpb }
    #|data:
    #|  - { mock: users, name: seen, json: null }
    #|stubs:
    #|  - id: spelled
    #|    mock: users
    #|    request: { path: /users.Users/Find, body: { json: { user_id: 42 } } }
    #|    variables:
    #|      user: ${body.userId}
    #|      by-proto-name: ${body.user_id ?? 'missing'}
    #|      statuses: { $each: body.history, as: s, do: "${s}" }
    #|      friend: ${find(body.friends, 'displayName', 'Ann').displayName}
    #|      friend-by-proto-name: ${find(body.friends, 'display_name', 'Ann') ?? 'missing'}
    #|    dataWrites:
    #|      - { op: set, bucket: seen, value: { user: "${body.userId}", by-proto-name: "${body.user_id ?? 'missing'}" } }
    #|    response:
    #|      template: true
    #|      json: { id: "${body.userId} ${body.user_id ?? 'missing'} ${body.profile.displayName}" }
  with_users_set(yaml, dir => {
    let _ = with_smock(["--dir", dir, "--port", "0"], smock => {
      let client = smock.h2c()
      defer client.close()
      let reply = client.call("/users.Users/Find", body=users_message("query"))
      // Found { id: "42 missing Tom" }: field 1, 14 octets, framed.
      inspect(
        reply.render(),
        content=(
          #|HEADERS
          #|  :status: 200
          #|  content-type: application/grpc
          #|  smock-mock: users; via=default
          #|  date: <now>
          #|DATA 00000000100a0e3432206d697373696e6720546f6d
          #|TRAILERS
          #|  grpc-status: 0
          #|(end)
        ),
      )
      inspect(
        smock.admin("GET", "/v1/mocks/users/variables").body,
        content=(
          #|{"variables":{"by-proto-name":"missing","friend":"Ann","friend-by-proto-name":"missing","statuses":["ACTIVE","SUSPENDED"],"user":42},"warnings":[]}
        ),
      )
      inspect(
        smock.admin("GET", "/v1/mocks/users/data/seen").body,
        content=(
          #|{"bucket":{"name":"seen","key":null,"newKey":null,"written":true,"value":{"user":42,"by-proto-name":"missing"}},"warnings":[]}
        ),
      )
    })
  })
}

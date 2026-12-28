# Host-side RPC assertion helper for the device verification app.
#
# Run from examples/verify_app with:
#   mix run --no-start scripts/rpc_check.exs --node verify_app_android@127.0.0.1
#
# Starts a short-lived host node, connects to the target node, and prints a
# Dala.Test snapshot as inspectable output. Exits non-zero when the node
# cannot be reached or the snapshot cannot be read.

{opts, _rest, _invalid} =
  OptionParser.parse(System.argv(),
    strict: [node: :string, cookie: :string, action: :string]
  )

cookie = String.to_atom(opts[:cookie] || System.get_env("VERIFY_COOKIE") || "dala_secret")
node_name = opts[:node] || System.get_env("VERIFY_NODE")

unless node_name do
  IO.puts(:stderr, "Usage: mix run --no-start scripts/rpc_check.exs --node <name@host> [--cookie cookie]")
  System.halt(2)
end

target = String.to_atom(node_name)

unless Node.alive?() do
  {:ok, _} = Node.start(:"verify_runner@127.0.0.1", :longnames)
end

Node.set_cookie(target, cookie)

case Node.connect(target) do
  true ->
    snapshot = Dala.Test.snapshot(target)
    IO.puts("connected=#{target}")
    IO.puts("screen=#{inspect(snapshot.screen)}")
    IO.puts("assigns=#{inspect(snapshot.assigns, limit: 50)}")
    IO.puts("nav_history_len=#{length(snapshot.nav_history)}")
    IO.puts("tree_type=#{inspect(get_in(snapshot, [:tree, :type]))}")
    IO.puts("logs=#{length(Dala.Test.logs(target, limit: 10))}")

  false ->
    IO.puts(:stderr, "failed to connect to #{target}")
    System.halt(1)

  :ignored ->
    IO.puts(:stderr, "local node is not alive; could not connect to #{target}")
    System.halt(1)
end

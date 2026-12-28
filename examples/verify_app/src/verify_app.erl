%% verify_app.erl — BEAM bootstrap for VerifyApp.
%% Called by the iOS/Android native launcher via -eval 'verify_app:start().'.
%% Starts the OTP ecosystem in order, then hands off to the Elixir app module.
-module(verify_app).
-export([start/0]).

start() ->
    step(1, fun() -> application:start(compiler) end),
    step(2, fun() -> application:start(elixir)   end),
    step(3, fun() -> application:start(logger)   end),
    step(4, fun() -> 'Elixir.Dala.Platform.Native':platform() end),
    step(5, fun() -> 'Elixir.VerifyApp.App':start() end),
    timer:sleep(infinity).

step(N, Fun) ->
    log_msg("step " ++ integer_to_list(N) ++ " starting"),
    Result = (try Fun() catch C:R -> {C, R} end),
    log_msg("step " ++ integer_to_list(N) ++ " => " ++
            lists:flatten(io_lib:format("~p", [Result]))).

log_msg(Msg) ->
    try 'Elixir.Dala.Platform.Native':log(Msg) catch _:_ -> ok end.

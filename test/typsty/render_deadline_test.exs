defmodule Typsty.RenderDeadlineTest do
  # These tests time renders, look at the number running in the whole VM, and change the
  # :max_concurrent_renders config, so they run on their own
  use ExUnit.Case, async: false

  alias Typsty.RenderError
  alias Typsty.Test.Helpers

  defmodule SlowDocument do
    use Typsty

    def render(assigns) do
      Process.sleep(150)
      ~TYPST"Hello"
    end
  end

  # A value that takes a while to encode, and tells a process when that starts
  defmodule SlowValue do
    defstruct [:value, :notify, delay: 150]
  end

  defimpl Typsty.Encoder, for: SlowValue do
    def encode(input) do
      if input.notify, do: send(input.notify, :encoding)
      Process.sleep(input.delay)
      input.value
    end
  end

  setup do
    # Renders from other tests that timed out may still be winding down
    assert Helpers.wait_until(fn -> Typsty.running_renders() == 0 end)
    on_exit(fn -> Application.delete_env(:typsty, :max_concurrent_renders) end)
  end

  # Takes several seconds, but is laid out page by page, so a cancelled render stops quickly.
  # Unique, so that Typst can't reuse an earlier render from its cache.
  defp long_document do
    id = System.unique_integer([:positive])
    Enum.map_join(1..2000, "\n#pagebreak()\n", fn page -> "= Document #{id}, page #{page}\n#lorem(300)" end)
  end

  # Renders with 600 ms of a 1000 ms timeout spent on encoding, returning how long it took.
  # The render starts with the rest, so it ends at about 1000 ms. With a timeout of its own
  # it would end after 1600 ms at the earliest, however fast the machine is.
  defp time_out_after_encoding(opts) do
    assigns = %{name: %SlowValue{value: "World", notify: self(), delay: 600}}
    started_at = System.monotonic_time(:millisecond)
    result = Typsty.to_pdf(long_document(), assigns, [timeout: 1_000] ++ opts)
    elapsed = System.monotonic_time(:millisecond) - started_at

    assert_received :encoding
    assert {:error, %RenderError{reason: :timeout, diagnostics: [%{message: message}]}} = result
    {elapsed, message}
  end

  test "the document callback consumes the render budget, including for bang functions" do
    assert {:error, %RenderError{reason: :timeout}} = SlowDocument.to_pdf(%{}, timeout: 100)
    assert_raise RenderError, fn -> SlowDocument.to_png!(%{}, timeout: 100) end
    assert {:ok, _} = SlowDocument.to_svg(%{}, timeout: :infinity)
  end

  test "a callback that uses up the budget stops the render before its assigns are encoded" do
    assigns = %{name: %SlowValue{value: "World", notify: self()}}

    assert {:error, %RenderError{reason: :timeout}} = SlowDocument.to_pdf(assigns, timeout: 100)
    refute_received :encoding

    assert {:ok, _} = SlowDocument.to_pdf(assigns, timeout: :infinity)
    assert_received :encoding
  end

  test "encoding consumes the render budget" do
    assigns = %{name: %SlowValue{value: "World"}}
    assert {:error, %RenderError{reason: :timeout}} = Typsty.to_svg("#assigns.name", assigns, timeout: 100)
    assert {:ok, _} = Typsty.to_svg("#assigns.name", assigns, timeout: :infinity)
  end

  test "the NIF gets what encoding left of the timeout, not a fresh one" do
    {elapsed, message} = time_out_after_encoding([])

    # The render had started, rather than being stopped before it reached the NIF
    assert message == "rendering didn't finish within the timeout (1000 ms), and is being cancelled"
    assert elapsed in 1_000..1_599
  end

  @tag :pool
  test "the pool gets what encoding left of the timeout, not a fresh one" do
    pool = start_supervised!({Typsty.Pool, size: 1})
    {elapsed, message} = time_out_after_encoding(pool: pool)

    # The render had reached a worker, rather than being stopped before
    assert message == "rendering didn't finish within the timeout (1000 ms), and its worker was stopped"
    assert elapsed in 1_000..1_599
  end

  test "a render whose result is only picked up after the deadline times out" do
    # A render waits for the only slot, and its process is suspended before it gets it. The
    # render finishes meanwhile, and the process resumes once the deadline has passed.
    Application.put_env(:typsty, :max_concurrent_renders, 1)
    blocker = spawn(fn -> Typsty.to_pdf(long_document(), %{}, timeout: :infinity) end)
    assert Helpers.wait_until(fn -> Typsty.running_renders() == 1 end)

    render = Task.async(fn -> Typsty.to_svg("late", %{}, timeout: 2_000) end)

    assert Helpers.wait_until(fn ->
             Process.info(render.pid, :current_function) == {:current_function, {Typsty, :await, 5}}
           end)

    :erlang.suspend_process(render.pid)
    Process.exit(blocker, :kill)
    assert Helpers.wait_until(fn -> Process.info(render.pid, :message_queue_len) == {:message_queue_len, 1} end)
    Process.sleep(2_000)
    :erlang.resume_process(render.pid)

    assert {:error, %RenderError{reason: :timeout, diagnostics: [%{message: message}]}} = Task.await(render)
    assert message == "rendering didn't finish within the timeout (2000 ms)"
  end
end

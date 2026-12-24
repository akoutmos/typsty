defmodule Typsty.RenderDeadlineTest do
  use ExUnit.Case, async: true

  alias Typsty.RenderError

  defmodule SlowDocument do
    use Typsty

    def render(assigns) do
      Process.sleep(150)
      ~TYPST"Hello"
    end
  end

  defmodule SlowValue do
    defstruct [:value]
  end

  defimpl Typsty.Encoder, for: SlowValue do
    def encode(input) do
      Process.sleep(150)
      input.value
    end
  end

  test "the document callback consumes the render budget, including for bang functions" do
    assert {:error, %RenderError{reason: :timeout}} = SlowDocument.to_pdf(%{}, timeout: 100)
    assert_raise RenderError, fn -> SlowDocument.to_png!(%{}, timeout: 100) end
    assert {:ok, _} = SlowDocument.to_svg(%{}, timeout: :infinity)
  end

  test "the NIF gets no fresh timeout after encoding" do
    assigns = %{name: %SlowValue{value: "World"}}
    assert {:error, %RenderError{reason: :timeout}} = Typsty.to_svg("#assigns.name", assigns, timeout: 100)
    assert {:ok, _} = Typsty.to_svg("#assigns.name", assigns, timeout: :infinity)
  end

  @tag :pool
  test "the pool gets no fresh timeout after encoding" do
    pool = start_supervised!({Typsty.Pool, size: 1})
    assigns = %{name: %SlowValue{value: "World"}}
    opts = [pool: pool, timeout: 100]
    assert {:error, %RenderError{reason: :timeout}} = Typsty.to_svg("#assigns.name", assigns, opts)
    assert {:ok, _} = Typsty.to_svg("#assigns.name", assigns, pool: pool, timeout: :infinity)
  end
end

defmodule Typsty.Telemetry do
  @moduledoc """
  Telemetry events for rendering documents.

  Typsty emits these events whenever a document is rendered, with `:telemetry.span/3`:

  * `[:typsty, :render, :start]` - rendering has begun
  * `[:typsty, :render, :stop]` - rendering has finished, successfully or with an error
  * `[:typsty, :render, :exception]` - rendering raised, for example because of an invalid
    option or assign. (Assigns that aren't a map, and templates that aren't a string or a
    `Typsty.Template`, raise before rendering begins, without any event.)

  | event        | measurements                       | metadata                                                              |
  | ------------ | ---------------------------------- | --------------------------------------------------------------------- |
  | `:start`     | `:system_time`, `:monotonic_time`  | `:module`, `:format`, `:template`                                     |
  | `:stop`      | `:duration`, `:monotonic_time`     | `:module`, `:format`, `:template`, `:result`, `:reason`, `:diagnostics` |
  | `:exception` | `:duration`, `:monotonic_time`     | `:module`, `:format`, `:template`, `:kind`, `:reason`, `:stacktrace`  |

  - `:duration` - how long rendering took, in native time units (convert it with
    `System.convert_time_unit/3`). It covers rendering the template, not a document
    module's `render/1`, which runs first. The `:timeout` option does cover `render/1`, so a
    render that times out there has a `:duration` of about zero.
  - `:module` - the document module, or `nil` for a template rendered with `Typsty.to_pdf/3`
    and the like.
  - `:format` - `:pdf`, `:png` or `:svg`.
  - `:template` - the `Typsty.Template` with `:assigns` cleared to `%{}` on every event.
    The source and location are preserved. Source text, diagnostics and exception
    details can still contain sensitive data. Choose the fields you log explicitly.
  - `:result` - `:ok`, or `:error` when the document couldn't be rendered.
  - `:reason` - for `:stop` events with an `:error` result, why: the `:reason` of the
    `Typsty.RenderError`. For `:exception` events, the exception.
  - `:diagnostics` - the warnings when the document rendered, or the errors when it didn't,
    as `Typsty.Diagnostic` structs.

  Every event's metadata also has `:telemetry_span_context`, which ties the events of a
  render together.
  """
end

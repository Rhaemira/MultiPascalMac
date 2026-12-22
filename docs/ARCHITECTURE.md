# Architecture

**Maintainer:** Amirali Yazdani

Multi-Pascal Mac has two front ends over one shared language/runtime core: the native macOS application and the `mpwin` command-line runner. The simulator is deterministic and single-threaded; its multiple processes and processors are modeled entities, not native worker threads. A `Machine` is mutable and not internally synchronized. It must have exclusive access during each execution operation and may be inspected only after that operation has returned.

## Component overview

```mermaid
flowchart TB
    subgraph Frontends[User-facing front ends]
        App[SwiftUI / AppKit app]
        CLI[mpwin command-line runner]
    end

    subgraph AppLayer[macOS application layer]
        Views[ContentViews · ExecutionViews · AuxiliaryViews]
        Editor[PascalCodeEditor]
        Model[MPWinAppModel]
        Prefs[MPPreferences]
        Settings[SettingsView]
    end

    subgraph Core[MPWinCore]
        Lexer[Syntax lexer]
        Parser[Parser]
        AST[AST]
        Loader[Loader]
        Program[CompiledProgram]
        Machine[Machine / scheduler]
        Eval[Evaluator]
        Values[Values / memory model]
        Trace[Process status · metrics · activity trace]
    end

    App --> Views
    App --> Editor
    App --> Model
    Views --> Model
    Editor --> Model
    Model --> Parser
    Model --> Loader
    Model --> Machine
    Prefs --> Settings
    Prefs --> Views
    Prefs --> Editor
    CLI --> Parser
    CLI --> Loader
    CLI --> Machine
    Parser --> Lexer
    Parser --> AST
    AST --> Loader
    Loader --> Program
    Program --> Machine
    Machine --> Eval
    Eval --> Values
    Machine --> Trace
    Trace --> Model
```

## Compile and execute flow

```mermaid
sequenceDiagram
    participant UI as SwiftUI / CLI
    participant P as Parser + Lexer
    participant L as Loader
    participant M as Machine
    participant E as Evaluator
    UI->>P: Source text
    P->>P: Tokenize and parse
    P-->>UI: AST or source diagnostic
    UI->>L: AST
    L-->>UI: CompiledProgram + source map
    UI->>M: Program + timing/scheduler options
    loop Scheduled instructions
        M->>E: Execute instruction for process
        E-->>M: State change / suspend / output / diagnostic
        M->>M: Update queues, virtual time and trace
    end
    M-->>UI: Snapshot, output, process state and metrics
```

## Responsibility boundaries

| Component | Responsibility |
| --- | --- |
| `MPWinCore/Syntax.swift` | Lexical tokens and source positions. |
| `MPWinCore/Parser.swift` and `AST.swift` | Grammar, expression precedence, and syntax tree. |
| `MPWinCore/Loader.swift` and `Program.swift` | Current compile-time semantic checks, code generation, source map, and compiled program representation. This is not yet a fully resolved typed IR. |
| `MPWinCore/Machine.swift` | Process state, scheduler queues, virtual processors, breakpoints, stepping, timing, and activity trace. |
| `MPWinCore/Evaluator.swift` and `Values.swift` | Runtime operations, value representation, and memory access. |
| `MPWinCore/DebuggerIntrospection.swift` | Read-only variable snapshots and safe watch-expression evaluation. Calls and channel reads are intentionally excluded from watches. |
| `MultiPascalMac/AppModel.swift` | UI-facing state, compilation/run lifecycle, asynchronous execution orchestration, debugger selections, and persisted watches. |
| `MultiPascalMac/MPPreferences.swift` | Persisted application appearance, editor theme, and accent color. |
| `MultiPascalMac/PascalCodeEditor.swift` | AppKit text system integration, source highlighting, gutter, breakpoint clicks, and execution-line navigation. |
| `MultiPascalMac/ContentViews.swift`, `ExecutionViews.swift`, `AuxiliaryViews.swift` | Workspace, results, process/activity views, dialogs, and commands. |
| `MultiPascalMac/SettingsView.swift` | User-selectable appearance and editor settings. |
| `mpwin/main.swift` | Scriptable command-line front end over the same core. |

## Debugger data path

A pause snapshot identifies the process and virtual processor responsible for the stop. `MPWinAppModel` uses that identity to select the process in the Processes view, populate the variable inspector, evaluate saved watches, and display a source-line jump action. Activity event selection uses the same process selection and reveals the event's source line where available. Breakpoint hit counts are tracked in the application model per source line.

Watch evaluation deliberately avoids routine and built-in calls, channel reads, and other operations that could advance execution or mutate runtime state. The displayed values are snapshots taken at a debugger pause, not live bindings that continue changing while execution runs.

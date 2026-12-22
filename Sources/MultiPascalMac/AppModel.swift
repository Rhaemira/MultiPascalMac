// Created by Amirali Yazdani on 10/16/26.
#if canImport(SwiftUI)
import AppKit
import Combine
import Foundation
import MPWinCore
import SwiftUI
import UniformTypeIdentifiers

/// Asks the editor to scroll to (and select) a source line. A new `id` is a new request.
struct LineRevealRequest: Equatable {
    let id = UUID()
    let line: Int
}

@MainActor
final class MPWinAppModel: ObservableObject {
    enum ResultsTab: String, CaseIterable, Identifiable {
        case output = "Output"
        case processes = "Processes"
        case metrics = "Metrics"
        case activity = "Activity"
        case diagnostics = "Diagnostics"

        var id: String { rawValue }
        var systemImage: String {
            switch self {
            case .output: return "terminal"
            case .processes: return "person.3.sequence"
            case .metrics: return "speedometer"
            case .activity: return "chart.bar.xaxis"
            case .diagnostics: return "exclamationmark.triangle"
            }
        }
    }

    enum SampleCategory: String, CaseIterable, Identifiable {
        case basics = "Basics"
        case sorts = "Parallel Sorts"
        case pools = "Worker Pools & Concurrency"
        case channels = "Channels & Pipelines"
        var id: String { rawValue }
    }

    struct SampleProgram: Identifiable, Hashable {
        let id: String
        let name: String
        let subtitle: String
        let category: SampleCategory
        let source: String
        let input: String?
        let systemImage: String
    }

    struct SimulationSnapshot: Sendable {
        let machine: Machine
        let outcome: RunOutcome
        let output: String
        let metrics: Metrics
        let processes: [ProcessStatus]
        let processorLoad: [Int]
        let processorBusyTime: [Int]
        let profile: [ProfileSample]
        let processorActivity: [ProcessorActivityEvent]
        let activityTraceTruncated: Bool
    }

    static let starterSource = """
    program ParallelExample;
    Architecture Shared(4);
    var a: array[1..8] of Integer;
    var i: Integer;
    begin
      forall i := 1 to 8 do
        a[i] := i * i;
      writeln(a[1], ' ', a[8]);
    end.
    """

    static let samples: [SampleProgram] = [
        SampleProgram(
            id: "hello",
            name: "Hello Parallel",
            subtitle: "Independent FORALL iterations",
            category: .basics,
            source: starterSource,
            input: nil,
            systemImage: "sparkles"),
        SampleProgram(
            id: "matrix",
            name: "Parallel Matrix Multiplication",
            subtitle: "Row-parallel 8x8 matrix product",
            category: .basics,
            source: """
            program ParallelMatrixMultiplication;
            Architecture Shared(4);

            const
              N = 8;

            type
              Matrix = array[1..N, 1..N] of Integer;

            var
              A, B, C: Matrix;
              i, j, k: Integer;
              CheckSum: Integer;

            begin
              for i := 1 to N do
                for j := 1 to N do
                  A[i, j] := i + j;

              for i := 1 to N do
                for j := 1 to N do
                  B[i, j] := i - j;

              forall i := 1 to N do
              begin
                for j := 1 to N do
                begin
                  C[i, j] := 0;
                  for k := 1 to N do
                    C[i, j] := C[i, j] + A[i, k] * B[k, j];
                end;
              end;

              CheckSum := 0;
              for i := 1 to N do
                for j := 1 to N do
                  CheckSum := CheckSum + C[i, j];

              writeln('C[1,1]   = ', C[1,1]);
              writeln('C[8,8]   = ', C[8,8]);
              writeln('Checksum = ', CheckSum);
            end.
            """,
            input: nil,
            systemImage: "square.grid.3x3.topleft.filled"),
        SampleProgram(
            id: "processors",
            name: "Processor Placement",
            subtitle: "Map each FORALL iteration with @",
            category: .basics,
            source: """
            program ProcessorPlacement;
            Architecture Shared(4);
            var
              A: array[0..3] of Integer;
              i: Integer;
            begin
              forall i := 0 to 3 do (@i)
                A[i] := %SELF;
              writeln(A[0], ' ', A[1], ' ', A[2], ' ', A[3]);
            end.
            """,
            input: nil,
            systemImage: "cpu"),
        SampleProgram(
            id: "readexample",
            name: "Sequential I/O · ReadExample",
            subtitle: "Standard Pascal input & output",
            category: .basics,
            source: """
            program ReadExample;
            var n: Integer;
            begin
              read(n);
              writeln('Value=', n);
            end.
            """,
            input: "42\n",
            systemImage: "keyboard"),
        SampleProgram(
            id: "ranksort",
            name: "RankSort · Input",
            subtitle: "Parallel rank calculation with user input",
            category: .sorts,
            source: """
            program RankSortInput;
            Architecture Shared(4);

            const
              N = 8;

            type
              ArrType = array[1..N] of Integer;

            var
              A, Sorted: ArrType;
              Rank: array[1..N] of Integer;
              i, j: Integer;

            begin
              writeln('Enter ', N, ' integers:');
              for i := 1 to N do
                read(A[i]);

              forall i := 1 to N do
              begin
                Rank[i] := 1;
                for j := 1 to N do
                  if (A[j] < A[i]) or
                     ((A[j] = A[i]) and (j < i)) then
                    Rank[i] := Rank[i] + 1;
              end;

              forall i := 1 to N do
                Sorted[Rank[i]] := A[i];

              writeln('Sorted:');
              for i := 1 to N do
                Write(Sorted[i], ' ');
              WriteLn;
            end.
            """,
            input: "5 2 8 1 9 3 7 4\n",
            systemImage: "arrow.up.arrow.down"),
        SampleProgram(
            id: "mergesort",
            name: "Parallel Merge Sort",
            subtitle: "Recursive FORK / JOIN divide-and-conquer",
            category: .sorts,
            source: """
            program MergeSortParallel;
            (* Recursive Fork/Join Parallel Merge Sort *)
            Architecture Shared(4);
            const
              N = 12;
            var
              A, Tmp: array[1..N] of Integer;
              i: Integer;

            procedure MergeHalves(lo, mid, hi: Integer);
            var leftIdx, rightIdx, dst: Integer;
            begin
              leftIdx := lo;
              rightIdx := mid + 1;
              dst := lo;
              while (leftIdx <= mid) and (rightIdx <= hi) do
              begin
                if A[leftIdx] <= A[rightIdx] then
                begin
                  Tmp[dst] := A[leftIdx];
                  leftIdx := leftIdx + 1;
                end
                else
                begin
                  Tmp[dst] := A[rightIdx];
                  rightIdx := rightIdx + 1;
                end;
                dst := dst + 1;
              end;
              while leftIdx <= mid do
              begin
                Tmp[dst] := A[leftIdx];
                leftIdx := leftIdx + 1;
                dst := dst + 1;
              end;
              while rightIdx <= hi do
              begin
                Tmp[dst] := A[rightIdx];
                rightIdx := rightIdx + 1;
                dst := dst + 1;
              end;
              for dst := lo to hi do
                A[dst] := Tmp[dst];
            end;

            procedure ParallelMergeSort(lo, hi, depth: Integer);
            var mid: Integer;
            begin
              if lo < hi then
              begin
                mid := (lo + hi) div 2;
                if depth < 2 then
                begin
                  fork ParallelMergeSort(lo, mid, depth + 1);
                  ParallelMergeSort(mid + 1, hi, depth + 1);
                  join;
                end
                else
                begin
                  ParallelMergeSort(lo, mid, depth + 1);
                  ParallelMergeSort(mid + 1, hi, depth + 1);
                end;
                MergeHalves(lo, mid, hi);
              end;
            end;

            begin
              A[1] := 42;  A[2] := 7;   A[3] := 99;  A[4] := 15;
              A[5] := 3;   A[6] := 64;  A[7] := 28;  A[8] := 11;
              A[9] := 55;  A[10] := 1;  A[11] := 80; A[12] := 19;

              ParallelMergeSort(1, N, 0);

              for i := 1 to N do
                write(A[i], ' ');
              writeln;
            end.
            """,
            input: nil,
            systemImage: "arrow.triangle.merge"),
        SampleProgram(
            id: "quicksort",
            name: "Parallel QuickSort",
            subtitle: "In-place partition with FORK / JOIN",
            category: .sorts,
            source: """
            program QuickSortParallel;
            (* Recursive Fork/Join Parallel Quicksort *)
            Architecture Shared(4);
            const
              N = 12;
            var
              A: array[1..N] of Integer;
              i: Integer;

            procedure ParallelQuickSort(lo, hi, depth: Integer);
            var pivot, leftIdx, rightIdx, t: Integer;
                didFork: Boolean;
            begin
              if lo < hi then
              begin
                pivot := A[(lo + hi) div 2];
                leftIdx := lo;
                rightIdx := hi;
                while leftIdx <= rightIdx do
                begin
                  while A[leftIdx] < pivot do leftIdx := leftIdx + 1;
                  while A[rightIdx] > pivot do rightIdx := rightIdx - 1;
                  if leftIdx <= rightIdx then
                  begin
                    t := A[leftIdx];
                    A[leftIdx] := A[rightIdx];
                    A[rightIdx] := t;
                    leftIdx := leftIdx + 1;
                    rightIdx := rightIdx - 1;
                  end;
                end;
                didFork := FALSE;
                if (lo < rightIdx) and (depth < 2) then
                begin
                  fork ParallelQuickSort(lo, rightIdx, depth + 1);
                  didFork := TRUE;
                end
                else if lo < rightIdx then
                  ParallelQuickSort(lo, rightIdx, depth + 1);

                if leftIdx < hi then
                  ParallelQuickSort(leftIdx, hi, depth + 1);

                if didFork then
                  join;
              end;
            end;

            begin
              A[1] := 34;  A[2] := 8;   A[3] := 64;  A[4] := 51;
              A[5] := 32;  A[6] := 21;  A[7] := 5;   A[8] := 89;
              A[9] := 13;  A[10] := 2;  A[11] := 77; A[12] := 44;

              ParallelQuickSort(1, N, 0);

              for i := 1 to N do
                write(A[i], ' ');
              writeln;
            end.
            """,
            input: nil,
            systemImage: "bolt.horizontal"),
        SampleProgram(
            id: "oddevensort",
            name: "Odd–Even Transposition Sort",
            subtitle: "Lockstep FORALL compare-exchange phases",
            category: .sorts,
            source: """
            program OddEvenSortParallel;
            (* Parallel Odd-Even Transposition Sort using lockstep FORALL phases *)
            Architecture Shared(4);
            const
              N = 8;
            var
              A: array[1..N] of Integer;
              phase, pairIdx, idx, t: Integer;
            begin
              A[1] := 73; A[2] := 18; A[3] := 45; A[4] := 9;
              A[5] := 61; A[6] := 27; A[7] := 84; A[8] := 12;

              for phase := 1 to N do
              begin
                if (phase mod 2) = 1 then
                  forall pairIdx := 1 to (N div 2) do
                  begin
                    idx := 2 * pairIdx - 1;
                    if A[idx] > A[idx + 1] then
                    begin
                      t := A[idx];
                      A[idx] := A[idx + 1];
                      A[idx + 1] := t;
                    end;
                  end
                else
                  forall pairIdx := 1 to ((N - 1) div 2) do
                  begin
                    idx := 2 * pairIdx;
                    if A[idx] > A[idx + 1] then
                    begin
                      t := A[idx];
                      A[idx] := A[idx + 1];
                      A[idx + 1] := t;
                    end;
                  end;
              end;

              for idx := 1 to N do
                write(A[idx], ' ');
              writeln;
            end.
            """,
            input: nil,
            systemImage: "arrow.left.and.right"),
        SampleProgram(
            id: "bitonicsort",
            name: "Bitonic Sort · Hypercube(3)",
            subtitle: "Batcher sorting network on 8-node hypercube",
            category: .sorts,
            source: """
            program BitonicSortParallel;
            (* Batcher's Bitonic Sorting Network for N = 8 on a 3D Hypercube (8 processors) *)
            Architecture Hypercube(3);
            const
              N = 8;
            var
              A: array[0..7] of Integer;
              Next: array[0..7] of Integer;
              stage, step, i, partner, k: Integer;
              ascending: Boolean;
            begin
              A[0] := 37; A[1] := 14; A[2] := 88; A[3] := 5;
              A[4] := 62; A[5] := 29; A[6] := 91; A[7] := 18;

              stage := 2;
              while stage <= N do
              begin
                step := stage div 2;
                while step >= 1 do
                begin
                  forall i := 0 to N - 1 do (@i)
                  begin
                    if ((i div step) mod 2) = 0 then
                      partner := i + step
                    else
                      partner := i - step;

                    ascending := ((i div stage) mod 2) = 0;

                    if i < partner then
                    begin
                      if ascending then
                      begin
                        if A[i] <= A[partner] then Next[i] := A[i] else Next[i] := A[partner];
                      end
                      else
                      begin
                        if A[i] >= A[partner] then Next[i] := A[i] else Next[i] := A[partner];
                      end;
                    end
                    else
                    begin
                      if ascending then
                      begin
                        if A[i] >= A[partner] then Next[i] := A[i] else Next[i] := A[partner];
                      end
                      else
                      begin
                        if A[i] <= A[partner] then Next[i] := A[i] else Next[i] := A[partner];
                      end;
                    end;
                  end;
                  for k := 0 to N - 1 do A[k] := Next[k];
                  step := step div 2;
                end;
                stage := stage * 2;
              end;

              for k := 0 to N - 1 do
                write(A[k], ' ');
              writeln;
            end.
            """,
            input: nil,
            systemImage: "cube"),
        SampleProgram(
            id: "shearsort",
            name: "Shear Sort · Mesh2(4)",
            subtitle: "2D mesh row/column snake-order sort",
            category: .sorts,
            source: """
            program ShearSortParallel;
            (* 2D Mesh Shear Sort on a 4x4 grid of 16 processors *)
            Architecture Mesh2(4);
            const
              M = 4;
            var
              Grid: array[0..3, 0..3] of Integer;
              phase, r, c: Integer;

            procedure SortRow(row: Integer; descending: Boolean);
            var i, j, t: Integer;
                swapNeeded: Boolean;
            begin
              for i := 0 to M - 2 do
                for j := 0 to M - 2 - i do
                begin
                  if descending then swapNeeded := Grid[row, j] < Grid[row, j + 1]
                  else swapNeeded := Grid[row, j] > Grid[row, j + 1];
                  if swapNeeded then
                  begin
                    t := Grid[row, j];
                    Grid[row, j] := Grid[row, j + 1];
                    Grid[row, j + 1] := t;
                  end;
                end;
            end;

            procedure SortCol(col: Integer);
            var i, j, t: Integer;
            begin
              for i := 0 to M - 2 do
                for j := 0 to M - 2 - i do
                  if Grid[j, col] > Grid[j + 1, col] then
                  begin
                    t := Grid[j, col];
                    Grid[j, col] := Grid[j + 1, col];
                    Grid[j + 1, col] := t;
                  end;
            end;

            begin
              Grid[0, 0] := 15; Grid[0, 1] := 3;  Grid[0, 2] := 11; Grid[0, 3] := 8;
              Grid[1, 0] := 6;  Grid[1, 1] := 14; Grid[1, 2] := 1;  Grid[1, 3] := 12;
              Grid[2, 0] := 16; Grid[2, 1] := 4;  Grid[2, 2] := 9;  Grid[2, 3] := 2;
              Grid[3, 0] := 10; Grid[3, 1] := 7;  Grid[3, 2] := 13; Grid[3, 3] := 5;

              (* log2(4) + 1 = 3 row+column phases *)
              for phase := 1 to 3 do
              begin
                forall r := 0 to M - 1 do
                  SortRow(r, (r mod 2) = 1);
                forall c := 0 to M - 1 do
                  SortCol(c);
              end;
              (* Final snake-order row pass *)
              forall r := 0 to M - 1 do
                SortRow(r, (r mod 2) = 1);

              for r := 0 to M - 1 do
              begin
                for c := 0 to M - 1 do
                  write(Grid[r, c]:3);
                writeln;
              end;
            end.
            """,
            input: nil,
            systemImage: "square.grid.4x3.fill"),
        SampleProgram(
            id: "workerpooldynamic",
            name: "Dynamic Worker Pool · Fork/Join",
            subtitle: "1-for-1 JOIN dispatch + Spinlock queue",
            category: .pools,
            source: """
            program WorkerPoolDynamic;
            (* Dynamic Fork/Join Worker Pool with Spinlock-protected task queue *)
            Architecture Shared(4);
            const
              NumTasks = 8;
              PoolSize = 3;
            var
              results: array[1..NumTasks] of Integer;
              queueLock: Spinlock;
              activeCount, nextTask, i, tid, spawned: Integer;

            procedure Worker(id, work: Integer);
            var k, acc: Integer;
            begin
              duration(10 * ((id mod 3) + 1));
              acc := 0;
              for k := 1 to work do
                acc := acc + k;
              results[id] := acc;
              lock(queueLock);
              activeCount := activeCount - 1;
              unlock(queueLock);
            end;

            begin
              nextTask := 1;
              activeCount := 0;
              spawned := 0;

              (* Fill the initial worker pool up to PoolSize concurrent workers *)
              while (spawned < PoolSize) and (nextTask <= NumTasks) do
              begin
                tid := nextTask;
                nextTask := nextTask + 1;
                lock(queueLock);
                activeCount := activeCount + 1;
                unlock(queueLock);
                fork Worker(tid, tid * 3);
                spawned := spawned + 1;
              end;

              (* As each single worker finishes (1-for-1 JOIN), dispatch the next task *)
              while nextTask <= NumTasks do
              begin
                join;
                tid := nextTask;
                nextTask := nextTask + 1;
                lock(queueLock);
                activeCount := activeCount + 1;
                unlock(queueLock);
                fork Worker(tid, tid * 3);
              end;

              (* Join the remaining in-flight workers in the pool *)
              for i := 1 to spawned do
                join;

              for i := 1 to NumTasks do
                write(results[i], ' ');
              writeln;
            end.
            """,
            input: nil,
            systemImage: "person.3.fill"),
        SampleProgram(
            id: "workerpoolchannels",
            name: "Channel Worker Pool · Star(4)",
            subtitle: "Master–worker channels with sentinel shutdown",
            category: .pools,
            source: """
            program WorkerPoolChannels;
            (* Master-Worker task pool using Star multicomputer topology and Channels *)
            Architecture Star(4);
            const
              NumWorkers = 3;
              NumJobs = 6;
            var
              taskChan: array[1..NumWorkers] of Channel of Integer;
              replyChan: Channel of Integer;
              workerIdx, jobIdx, total, part: Integer;

            procedure ChannelWorker(id: Integer);
            var job: Integer;
            begin
              job := taskChan[id];
              while job <> -1 do
              begin
                duration(15);
                replyChan := job * job;
                job := taskChan[id];
              end;
            end;

            begin
              total := 0;
              for workerIdx := 1 to NumWorkers do
                fork (@workerIdx Port taskChan[workerIdx]) ChannelWorker(workerIdx);

              (* Round-robin dispatch jobs to workers *)
              for jobIdx := 1 to NumJobs do
              begin
                workerIdx := ((jobIdx - 1) mod NumWorkers) + 1;
                taskChan[workerIdx] := jobIdx;
              end;

              (* Send sentinel -1 to shut down each worker cleanly *)
              for workerIdx := 1 to NumWorkers do
                taskChan[workerIdx] := -1;

              (* Gather one reply per job *)
              (Port replyChan) begin
                for jobIdx := 1 to NumJobs do
                begin
                  part := replyChan;
                  total := total + part;
                end;
              end;

              for workerIdx := 1 to NumWorkers do
                join;

              writeln('Jobs=', NumJobs, ' SumOfSquares=', total);
            end.
            """,
            input: nil,
            systemImage: "star.circle"),
        SampleProgram(
            id: "channels",
            name: "Channel Communication",
            subtitle: "FORK + channel + JOIN",
            category: .channels,
            source: """
            program Channels;
            Architecture Shared(2);
            var
              C: Channel of Integer;
              X: Integer;
            begin
              fork C := 42;
              X := C;
              writeln('Received: ', X);
              join;
            end.
            """,
            input: nil,
            systemImage: "arrow.left.arrow.right"),
        SampleProgram(
            id: "pipeline",
            name: "4-Stage Channel Pipeline · Line(4)",
            subtitle: "Linear pipeline with array of channels",
            category: .channels,
            source: """
            program PipelineChannels;
            (* 4-stage Linear Pipeline communicating via an array of Channels *)
            Architecture Line(4);
            const
              LastStage = 3;
            var
              PipeValue: array[0..LastStage] of Channel of Integer;
              outputCount, v: Integer;

            procedure Stage(p: Integer);
            var token: Integer;
            begin
              token := PipeValue[p - 1];
              while token <> -1 do
              begin
                duration(10);
                PipeValue[p] := token * 2 + p;
                token := PipeValue[p - 1];
              end;
              PipeValue[p] := -1;
            end;

            begin
              for outputCount := 1 to LastStage do
                fork (@outputCount Port PipeValue[outputCount - 1]) Stage(outputCount);

              (* Stream tokens through stages within MPWin default packet buffer size *)
              PipeValue[0] := 1;
              PipeValue[0] := 2;
              duration(15);
              PipeValue[0] := 3;
              PipeValue[0] := 4;
              duration(15);
              PipeValue[0] := -1;

              (* Collect processed tokens exiting the final channel *)
              v := PipeValue[LastStage];
              while v <> -1 do
              begin
                write(v, ' ');
                v := PipeValue[LastStage];
              end;
              writeln;

              for outputCount := 1 to LastStage do
                join;
            end.
            """,
            input: nil,
            systemImage: "point.3.connected.trianglepath.dotted")
    ]

    @Published var source: String = MPWinAppModel.starterSource {
        didSet {
            guard !suppressDirtyTracking else { return }
            let wasAwaitingInput = awaitingInput
            isDirty = true
            isSourceOutOfDate = true
            // The debugger and an input replay both refer to the old compiled source.
            // Discard them rather than leave stale line markers or a prompt attached to it.
            invalidateExecution(clearMachine: true)
            breakpoints.removeAll()
            statusMessage = wasAwaitingInput
                ? "Source changed · run again to restart"
                : "Source changed · compile or run to restart"
        }
    }
    /// The source buffer has unsaved changes on disk. Compilation must not clear this flag.
    @Published private(set) var isDirty = false
    /// The current source does not match `compiledProgram` (or has not compiled yet).
    @Published private(set) var isSourceOutOfDate = true
    @Published private(set) var fileURL: URL?
    @Published private(set) var documentName = "Untitled"
    @Published private(set) var compiledProgram: CompiledProgram?
    @Published private(set) var machine: Machine?
    @Published private(set) var output = ""
    @Published private(set) var diagnostics = ""
    @Published private(set) var statusMessage = "Ready"
    @Published private(set) var metrics = Metrics()
    @Published private(set) var processes: [ProcessStatus] = []
    @Published private(set) var processorLoad: [Int] = []
    /// Exact accumulated execution/context-switch cost per configured processor.
    @Published private(set) var processorBusyTime: [Int] = []
    @Published private(set) var profile: [ProfileSample] = []
    @Published private(set) var processorActivity: [ProcessorActivityEvent] = []
    @Published private(set) var activityTraceTruncated = false
    @Published private(set) var lastOutcome: RunOutcome?
    @Published private(set) var isRunning = false
    @Published private(set) var breakpointHitCounts: [Int: Int] = [:]
    @Published private(set) var debuggerVariables: [DebugVariable] = []
    @Published private(set) var debugChannelStates: [DebugChannelState] = []
    @Published private(set) var watchResults: [DebugWatchResult] = []
    @Published private(set) var watchExpressions: [String] = []
    @Published var watchInput = ""
    @Published var selectedProcessID: Int? {
        didSet { refreshDebuggerState() }
    }

    @Published var selectedTab: ResultsTab = .output
    @Published var breakpointText = ""
    @Published var breakpoints: Set<Int> = []
    @Published var showingParameters = false
    @Published var showingAbout = false
    @Published var showingSettings = false
    @Published var showingInput = false
    @Published var inputText = ""
    /// True while a run is paused at a READ that has no data; the Output tab then shows a
    /// console field. The run is replayed with each typed line appended (it is deterministic).
    @Published private(set) var awaitingInput = false
    @Published private(set) var revealRequest: LineRevealRequest?
    private var typedInput = ""
    private var inputReplayCheckpoint: InputReplayCheckpoint?
    private var stepAfterInput = false
    @Published private(set) var inputSourceName: String?
    @Published var options = ProgramOptions()

    private var suppressDirtyTracking = false
    private var operationID = UUID()
    private var cancellationToken: SimulationCancellation?

    init() {
        watchExpressions = UserDefaults.standard.stringArray(forKey: "multipascal.debugger.watchExpressions") ?? []
    }

    var sourceLineCount: Int {
        max(1, source.split(separator: "\n", omittingEmptySubsequences: false).count)
    }

    var executableLineCount: Int {
        guard !isSourceOutOfDate else { return 0 }
        return compiledProgram?.executableLines.count ?? 0
    }

    /// Lines typed into the console so far, for display.
    var typedInputLines: [String] {
        typedInput.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map(String.init)
    }

    /// Execution markers are only meaningful while the machine is paused on the current source.
    private var showsExecutionMarkers: Bool {
        guard machine != nil, !isSourceOutOfDate, !isRunning, let outcome = lastOutcome else { return false }
        return outcome != .completed
    }

    /// Source lines at which some live process is stopped.
    var activeSourceLines: Set<Int> {
        guard showsExecutionMarkers else { return [] }
        return Set(processes.filter { $0.state != .terminated && $0.lineNumber > 0 }.map(\.lineNumber))
    }

    /// The line to emphasise: the breakpoint hit, otherwise the lowest-numbered live process
    /// that is able to run (falling back to any live process).
    var focusSourceLine: Int? {
        guard showsExecutionMarkers else { return nil }
        if let stoppedLine = machine?.stoppedAtLine, stoppedLine > 0 { return stoppedLine }
        if let stoppedID = machine?.stoppedAtProcessID,
           let stoppedProcess = processes.first(where: { $0.id == stoppedID }),
           stoppedProcess.lineNumber > 0 { return stoppedProcess.lineNumber }
        let live = processes.filter { $0.state != .terminated && $0.lineNumber > 0 }
            .sorted { $0.id < $1.id }
        return (live.first { $0.state != .blocked } ?? live.first)?.lineNumber
    }

    /// The source line a compile error points at, taken from the formatted diagnostic.
    var diagnosticLine: Int? {
        // Compiler diagnostics include a source excerpt (`12 │ ...`); runtime errors
        // are formatted as `Runtime error: 12:8: ...`. Support both so the editor,
        // gutter and Diagnostics tab agree about where the error occurred.
        let patterns = [
            #"(?m)^\s*(\d+)\s+│"#,
            #"(?i)\b(?:syntax|semantic|runtime) error:\s*(\d+):\d+\b"#,
            #"(?i)\bline\s+(\d+)\s+is not an executable\b"#,
            #"(?m)^\s*(\d+):\d+:\s*"#
        ]
        let fullRange = NSRange(diagnostics.startIndex..<diagnostics.endIndex, in: diagnostics)
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: diagnostics, range: fullRange),
                  let numberRange = Range(match.range(at: 1), in: diagnostics),
                  let line = Int(diagnostics[numberRange]),
                  line > 0, line <= sourceLineCount else { continue }
            return line
        }
        return nil
    }

    var architectureText: String {
        guard !isSourceOutOfDate, let architecture = compiledProgram?.architecture else {
            return "Compile required"
        }
        let count = architecture.topology.processorCount(parameter: architecture.parameter)
        return "\(architecture.topology.rawValue)(\(architecture.parameter)) · \(count) processors"
    }

    /// The configured topology count is authoritative even when only one worker
    /// happened to execute or no activity event was emitted for an idle processor.
    var configuredProcessorCount: Int {
        guard !isSourceOutOfDate, let architecture = compiledProgram?.architecture else {
            return max(max(processorLoad.count, processorBusyTime.count), 1)
        }
        return max(1, architecture.topology.processorCount(parameter: architecture.parameter))
    }

    var fileDisplayName: String {
        if documentName.isEmpty { return "Untitled" }
        return documentName
    }

    var usedProcessorCount: Int {
        guard !processes.isEmpty else { return 0 }
        return Set(processes.map(\.processor)).count
    }

    var hasCompiledProgram: Bool { compiledProgram != nil && !isSourceOutOfDate }

    /// Human-readable execution context for the Output pane and debugger inspector.
    var pauseSummary: String? {
        guard !isRunning, machine != nil,
              lastOutcome?.canResumeExecution == true,
              let processID = machine?.stoppedAtProcessID ?? selectedProcessID,
              let process = processes.first(where: { $0.id == processID }) else { return nil }
        let line = machine?.stoppedAtLine ?? process.lineNumber
        guard line > 0 else { return "Paused · Process P\(processID) · Processor \(process.processor)" }
        return "Paused · Line \(line) · Process P\(processID) · Processor \(process.processor)"
    }

    // MARK: Compilation / execution

    @discardableResult
    func compile() -> Bool {
        guard !isRunning else {
            statusMessage = "Stop the simulation before compiling"
            return false
        }
        isSourceOutOfDate = true
        invalidateExecution(clearMachine: true)
        do {
            var parser = try Parser(source: source)
            let unit = try parser.parseProgram()
            let program = try Loader.load(unit)
            compiledProgram = program
            breakpoints = Set(breakpoints.filter { program.executableLines.contains($0) })
            diagnostics = ""
            isSourceOutOfDate = false
            statusMessage = "Compiled · \(program.executableLines.count) executable lines"
            selectedTab = .output
            return true
        } catch {
            compiledProgram = nil
            diagnostics = format(error: error)
            statusMessage = "Compilation failed"
            selectedTab = .diagnostics
            return false
        }
    }

    func run() {
        guard !isRunning else { return }
        if compiledProgram == nil || isSourceOutOfDate {
            guard compile() else { return }
        }
        guard let program = compiledProgram else { return }
        // A fresh run starts with no console input. If the program reads more than the loaded
        // input provides, the Output tab asks for it line by line instead of failing.
        typedInput = ""
        awaitingInput = false
        inputReplayCheckpoint = nil
        stepAfterInput = false
        startBackgroundRun(program: program, machine: nil)
    }

    /// Sends one console line to a run that is waiting for input.
    func submitConsoleLine(_ line: String) {
        guard awaitingInput, !isRunning else { return }
        if isSourceOutOfDate || compiledProgram == nil {
            run()
            return
        }
        guard let program = compiledProgram else { return }
        typedInput += line + "\n"
        awaitingInput = false
        startBackgroundRun(program: program, machine: nil)
    }

    func runWithInput() {
        guard !isRunning else { return }
        if compiledProgram == nil || isSourceOutOfDate {
            guard compile() else { return }
        }
        guard let program = compiledProgram else { return }

        options.input = inputText
        inputSourceName = "Console input"
        showingInput = false
        typedInput = ""
        awaitingInput = false
        inputReplayCheckpoint = nil
        if stepAfterInput {
            stepAfterInput = false
            step()
            return
        }
        startBackgroundRun(program: program, machine: nil)
    }

    /// Continue is only meaningful after a debugger pause or a completed single-step.
    /// Cancelled runs are allowed because Continue intentionally starts them afresh.
    var canContinue: Bool {
        guard !isRunning, machine != nil, let lastOutcome else { return false }
        return lastOutcome.canResumeExecution || lastOutcome == .cancelled
    }

    func continueRun() {
        guard !isRunning else { return }
        if awaitingInput {
            statusMessage = "Type the requested input in the Output tab first"
            return
        }
        // Never continue a machine compiled from an older source buffer.
        if isSourceOutOfDate || compiledProgram == nil {
            run()
            return
        }
        if case .cancelled? = lastOutcome {
            run()
            return
        }
        guard lastOutcome?.canResumeExecution == true else {
            statusMessage = "Nothing to continue. Run the program again or reset it."
            return
        }
        if let machine {
            startBackgroundRun(program: machine.program, machine: machine)
        } else {
            run()
        }
    }

    func step() {
        guard !isRunning else { return }
        if awaitingInput {
            statusMessage = "Type the requested input in the Output tab first"
            return
        }
        if compiledProgram == nil || isSourceOutOfDate {
            guard compile() else { return }
        }
        guard let program = compiledProgram else { return }
        // A stopped machine's token stays cancelled, so stepping it again would only
        // report "Stopped". Start over instead, as Continue does.
        if case .cancelled? = lastOutcome { machine = nil }
        let current: Machine
        if let machine {
            current = machine
        } else {
            // Stepping cannot replay a run, so it needs its input before the first step.
            if program.requiresInput && options.input == nil && typedInput.isEmpty {
                inputText = ""
                inputSourceName = nil
                stepAfterInput = true
                showingInput = true
                statusMessage = "Stepping needs input first"
                selectedTab = .output
                return
            }
            let token = SimulationCancellation()
            cancellationToken = token
            current = Machine(program: program, options: effectiveOptions, cancellation: token)
            current.start()
            machine = current
        }
        // A single statement can call a function that never returns, so the step runs
        // off the main thread where Stop can still cancel it.
        startBackgroundRun(program: program, machine: current, action: .step)
    }

    func stepOver() {
        guard !isRunning else { return }
        guard !awaitingInput else {
            statusMessage = "Type the requested input in the Output tab first"
            return
        }
        if compiledProgram == nil || isSourceOutOfDate {
            guard compile() else { return }
        }
        guard let current = machine, lastOutcome?.canResumeExecution == true else {
            statusMessage = "Step Over needs a paused execution. Use Step or Run first."
            return
        }
        startBackgroundRun(program: current.program, machine: current,
                          action: .stepOver(selectedProcessID ?? current.stoppedAtProcessID))
    }

    func addWatchExpression() {
        let expression = watchInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expression.isEmpty else { return }
        guard !watchExpressions.contains(where: { $0.caseInsensitiveCompare(expression) == .orderedSame }) else {
            watchInput = ""
            return
        }
        watchExpressions.append(expression)
        watchInput = ""
        UserDefaults.standard.set(watchExpressions, forKey: "multipascal.debugger.watchExpressions")
        refreshDebuggerState()
    }

    func removeWatchExpression(_ expression: String) {
        watchExpressions.removeAll { $0 == expression }
        UserDefaults.standard.set(watchExpressions, forKey: "multipascal.debugger.watchExpressions")
        refreshDebuggerState()
    }

    func revealCurrentExecution() {
        guard let line = focusSourceLine else { return }
        reveal(line: line)
    }

    func selectProcess(_ processID: Int?) {
        selectedProcessID = processID
        refreshDebuggerState()
    }

    private func refreshDebuggerState() {
        // The simulator is mutated on a detached worker during execution. Never
        // inspect its process/frame storage from the UI while that worker is active.
        guard !isRunning, let machine else {
            debuggerVariables = []
            debugChannelStates = []
            watchResults = []
            return
        }
        let processID = selectedProcessID ?? machine.stoppedAtProcessID
            ?? processes.first(where: { $0.state != .terminated })?.id
        guard let processID else {
            debuggerVariables = []
            debugChannelStates = []
            watchResults = []
            return
        }
        debuggerVariables = machine.debugVariables(for: processID)
        debugChannelStates = machine.debugChannelStates(for: processID)
        watchResults = watchExpressions.map { machine.evaluateWatchExpression($0, for: processID) }
    }

    func reset() {
        operationID = UUID()
        cancellationToken?.cancel()
        cancellationToken = nil
        isRunning = false
        machine = nil
        output = ""
        diagnostics = ""
        metrics = Metrics()
        processes = []
        processorLoad = []
        processorBusyTime = []
        profile = []
        processorActivity = []
        activityTraceTruncated = false
        lastOutcome = nil
        breakpointHitCounts = [:]
        selectedProcessID = nil
        debuggerVariables = []
        debugChannelStates = []
        watchResults = []
        typedInput = ""
        inputReplayCheckpoint = nil
        awaitingInput = false
        stepAfterInput = false
        statusMessage = compiledProgram == nil ? "Ready" : "Program reset"
        selectedTab = .output
    }

    func addBreakpoint() {
        guard !isRunning else {
            statusMessage = "Stop the simulation before changing breakpoints"
            return
        }
        let rawLine = breakpointText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let line = Int(rawLine), line > 0 else {
            diagnostics = "Enter a positive source line number to add a breakpoint."
            statusMessage = "Breakpoint rejected · invalid line"
            selectedTab = .diagnostics
            return
        }

        // The compiled program may be stale while the editor contains unsaved changes.
        // Compile first so the line is checked against the exact source visible on screen.
        if compiledProgram == nil || isSourceOutOfDate {
            guard compile() else { return }
        }
        guard compiledProgram?.executableLines.contains(line) == true else {
            diagnostics = "Line \(line) is not an executable line in the current program. Choose a line containing a statement."
            statusMessage = "Breakpoint rejected · line \(line) is not executable"
            selectedTab = .diagnostics
            return
        }
        breakpoints.insert(line)
        breakpointText = ""
        diagnostics = lastOutcome?.diagnosticText ?? ""
        syncMachineBreakpoints()
        if diagnostics.isEmpty {
            selectedTab = .output
        } else {
            selectedTab = .diagnostics
        }
        statusMessage = "Breakpoint added · line \(line)"
    }

    /// Toggles a breakpoint from the editor gutter. Only executable lines can hold one.
    func toggleBreakpoint(line: Int) {
        guard !isRunning else {
            statusMessage = "Stop the simulation before changing breakpoints"
            return
        }
        guard line > 0 else { return }
        // Compile dirty text before deciding whether a breakpoint already exists. Source
        // edits clear stale breakpoints, so a gutter click can safely add one to the new code.
        if compiledProgram == nil || isSourceOutOfDate {
            guard compile() else { return }
        }
        if breakpoints.contains(line) {
            removeBreakpoint(line)
            statusMessage = "Breakpoint removed · line \(line)"
            return
        }
        guard compiledProgram?.executableLines.contains(line) == true else {
            diagnostics = "Line \(line) is not an executable line in the current program. Choose a line containing a statement."
            statusMessage = "Breakpoint rejected · line \(line) is not executable"
            selectedTab = .diagnostics
            return
        }
        breakpoints.insert(line)
        syncMachineBreakpoints()
        statusMessage = "Breakpoint added · line \(line)"
    }

    /// Scrolls the editor to a line and selects it.
    func reveal(line: Int) {
        guard line > 0 else { return }
        revealRequest = LineRevealRequest(line: line)
    }

    func removeBreakpoint(_ line: Int) {
        guard !isRunning, breakpoints.remove(line) != nil else { return }
        breakpointHitCounts[line] = nil
        syncMachineBreakpoints()
        statusMessage = "Breakpoint removed · line \(line)"
    }

    func clearBreakpoints() {
        guard !isRunning else {
            statusMessage = "Stop the simulation before changing breakpoints"
            return
        }
        breakpoints.removeAll()
        breakpointHitCounts = [:]
        syncMachineBreakpoints()
        statusMessage = "Breakpoints cleared"
    }

    /// The background run reads `machine.breakpoints`, so it is only written while idle;
    /// the next Run/Continue copies `breakpoints` into the machine anyway.
    private func syncMachineBreakpoints() {
        guard !isRunning else { return }
        machine?.breakpoints = breakpoints
    }

    func stop() {
        guard isRunning else { return }
        cancellationToken?.cancel()
        statusMessage = "Stopping…"
    }

    // MARK: Documents / samples

    func newFile() {
        guard !isRunning else {
            statusMessage = "Stop the simulation before replacing the source"
            return
        }
        guard confirmReplacingCurrentSource() else { return }
        operationID = UUID()
        suppressDirtyTracking = true
        source = Self.starterSource
        suppressDirtyTracking = false
        isDirty = false
        isSourceOutOfDate = true
        fileURL = nil
        documentName = "Untitled"
        breakpoints.removeAll()
        clearInput()
        compiledProgram = nil
        reset()
        statusMessage = "New document"
    }

    func openSample(_ sample: SampleProgram) {
        guard !isRunning else {
            statusMessage = "Stop the simulation before replacing the source"
            return
        }
        guard confirmReplacingCurrentSource() else { return }
        operationID = UUID()
        suppressDirtyTracking = true
        source = sample.source
        suppressDirtyTracking = false
        isDirty = false
        isSourceOutOfDate = true
        fileURL = nil
        documentName = sample.name
        breakpoints.removeAll()
        compiledProgram = nil
        inputSourceName = nil
        inputText = sample.input ?? ""
        options.input = sample.input
        reset()
        statusMessage = "Loaded sample · \(sample.name)"
    }

    func openSource() {
        guard !isRunning else {
            statusMessage = "Stop the simulation before opening a source file"
            return
        }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = sourceFileTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadSource(url: url)
    }

    func loadSource(url: URL) {
        guard !isRunning else {
            statusMessage = "Stop the simulation before replacing the source"
            return
        }
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            guard confirmReplacingCurrentSource() else { return }
            suppressDirtyTracking = true
            source = text
            suppressDirtyTracking = false
            isDirty = false
            isSourceOutOfDate = true
            fileURL = url
            documentName = url.lastPathComponent
            breakpoints.removeAll()
            compiledProgram = nil
            reset()
            statusMessage = "Opened · \(url.lastPathComponent)"
        } catch {
            diagnostics = error.localizedDescription
            selectedTab = .diagnostics
            statusMessage = "Could not open file"
        }
    }

    func saveSource() {
        if let url = fileURL {
            writeSource(to: url)
            return
        }
        saveSourceAs()
    }

    func saveSourceAs() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [mpfType, .plainText]
        panel.nameFieldStringValue = (documentName == "Untitled" ? "Untitled" : URL(fileURLWithPath: documentName).deletingPathExtension().lastPathComponent) + ".mpf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        writeSource(to: url)
    }

    // MARK: Input

    func openInputSheet() {
        guard !isRunning else {
            statusMessage = "Stop the simulation before changing input"
            return
        }
        stepAfterInput = false
        if inputText.isEmpty, let value = options.input { inputText = value }
        showingInput = true
    }

    func loadInputFile() {
        guard !isRunning else {
            statusMessage = "Stop the simulation before changing input"
            return
        }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, UTType(filenameExtension: "in") ?? .plainText,
                                     UTType(filenameExtension: "dat") ?? .plainText]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            reset()
            inputText = text
            options.input = text
            inputSourceName = url.lastPathComponent
            statusMessage = "Input loaded · \(url.lastPathComponent) · run again to apply"
        } catch {
            diagnostics = error.localizedDescription
            statusMessage = "Could not load input file"
            selectedTab = .diagnostics
        }
    }

    func clearInput() {
        guard !isRunning else {
            statusMessage = "Stop the simulation before clearing input"
            return
        }
        let hadInputOrPendingRead = !inputText.isEmpty || options.input != nil
            || inputSourceName != nil || awaitingInput || isRunning
        if hadInputOrPendingRead { reset() }
        inputText = ""
        options.input = nil
        inputSourceName = nil
        statusMessage = "Input source cleared · run again to apply"
    }

    // MARK: Parameters / log

    func applyTiming(_ timing: TimingModel) {
        guard !isRunning else {
            statusMessage = "Stop the simulation before changing parameters"
            return
        }
        options.timing = timing
        invalidateExecution(clearMachine: true)
        statusMessage = "Parameters applied · run again to apply"
    }

    func applySimulationSettings(timeLimitText: String, policy: SchedulingPolicy, seedText: String,
                                 timing: TimingModel) {
        guard !isRunning else {
            statusMessage = "Stop the simulation before changing parameters"
            return
        }
        let trimmed = timeLimitText.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedLimit = trimmed.isEmpty ? nil : Int(trimmed)
        let validLimit = trimmed.isEmpty || (parsedLimit.map { $0 > 0 } ?? false)
        guard validLimit,
              let parsedSeed = UInt64(seedText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            statusMessage = "Parameters not applied · check the time alarm and random seed"
            diagnostics = "Invalid simulation parameters. The time alarm must be blank or a positive integer, and the random seed must be a non-negative integer."
            selectedTab = .diagnostics
            return
        }
        options.timeLimit = parsedLimit
        options.policy = policy
        options.seed = parsedSeed
        applyTiming(timing)
    }

    func resetParametersToDefaults() {
        guard !isRunning else {
            statusMessage = "Stop the simulation before resetting parameters"
            return
        }
        options = ProgramOptions()
        inputText = ""
        inputSourceName = nil
        invalidateExecution(clearMachine: true)
        statusMessage = "Parameters reset to defaults · run again to apply"
    }

    func saveLogFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "MultiPascal-Log.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = output + "\n\n" + metrics.report(processorsUsed: maxUsedProcessorCount())
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            statusMessage = "Log saved"
        } catch {
            diagnostics = error.localizedDescription
            statusMessage = "Could not save log"
            selectedTab = .diagnostics
        }
    }

    // MARK: Helpers

    /// Prevents New/Open/Sample actions from silently discarding edits. If Save is
    /// selected but the save panel is cancelled, the replacement is cancelled too.
    private func confirmReplacingCurrentSource() -> Bool {
        guard isDirty else { return true }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Save changes to \(fileDisplayName)?"
        alert.informativeText = "Your source has unsaved changes. Save them before replacing this document?"
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Discard Changes")
        alert.addButton(withTitle: "Cancel")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            saveSource()
            return !isDirty
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    private var mpfType: UTType {
        UTType(filenameExtension: "mpf") ?? .plainText
    }

    private var sourceFileTypes: [UTType] {
        [mpfType, .plainText, UTType(filenameExtension: "pas") ?? .plainText,
         UTType(filenameExtension: "pascal") ?? .plainText]
    }

    private enum BackgroundAction: Equatable {
        case run
        case step
        case stepOver(Int?)
    }

    /// The options with the console lines typed so far appended to any loaded input.
    private var effectiveOptions: ProgramOptions {
        var effective = options
        let base = options.input ?? ""
        let separator = base.isEmpty || base.hasSuffix("\n") || base.hasSuffix("\r") ? "" : "\n"
        effective.input = base + (typedInput.isEmpty ? "" : separator + typedInput)
        return effective
    }

    private func startBackgroundRun(program: CompiledProgram, machine existingMachine: Machine?,
                                    action: BackgroundAction = .run) {
        let opID = UUID()
        operationID = opID
        let configuredBreakpoints = breakpoints
        let configuredOptions = effectiveOptions
        let replayCheckpoint = (action == .run && existingMachine == nil)
            ? inputReplayCheckpoint : nil
        isRunning = true
        switch action {
        case .run:
            statusMessage = existingMachine == nil ? "Running…" : "Continuing…"
            selectedTab = .output
            diagnostics = ""
            // A fresh run should not leave the previous run's metrics/processes visible
            // while the new snapshot is being calculated. Keep state during input replay,
            // where the already-produced prompt/output is still relevant.
            if existingMachine == nil && replayCheckpoint == nil {
                output = ""
                metrics = Metrics()
                processes = []
                processorLoad = []
                processorBusyTime = []
                profile = []
                processorActivity = []
                activityTraceTruncated = false
                lastOutcome = nil
            }
        case .step:
            statusMessage = "Stepping…"
        case .stepOver:
            statusMessage = "Stepping over…"
        }
        let token = existingMachine == nil ? SimulationCancellation() : cancellationToken
        if existingMachine == nil { cancellationToken = token }
        Task {
            let snapshot = await Task.detached(priority: .userInitiated) {
                let current = existingMachine ?? Machine(program: program, options: configuredOptions, cancellation: token)
                current.breakpoints = configuredBreakpoints
                if existingMachine == nil {
                    current.breakpointReplayCheckpoint = replayCheckpoint
                    current.start()
                }
                let outcome: RunOutcome
                switch action {
                case .run:
                    current.collectProfile = true
                    outcome = current.run()
                case .step:
                    outcome = current.step()
                case .stepOver(let processID):
                    outcome = current.stepOver(processID: processID)
                }
                return SimulationSnapshot(
                    machine: current,
                    outcome: outcome,
                    output: current.output,
                    metrics: current.metrics,
                    processes: current.status,
                    processorLoad: current.processorLoad,
                    processorBusyTime: current.processorBusyTime,
                    profile: current.profile,
                    processorActivity: current.processorActivity,
                    activityTraceTruncated: current.activityTraceTruncated)
            }.value
            guard operationID == opID else { return }
            // The detached simulator has finished mutating the machine. Mark it
            // idle before refreshing debugger snapshots on the main actor.
            isRunning = false
            apply(snapshot: snapshot)
            // Keep the token: the machine holds it, and Continue after a breakpoint
            // reuses it, so Stop must still be able to cancel that run.
            statusMessage = outcomeStatus(snapshot.outcome)
            guard action == .run else { return }
            // The program tried to READ past the end of the input: wait for the user to type
            // more, then replay. Output so far (usually the prompt) stays visible.
            if case .runtimeError = snapshot.outcome, snapshot.machine.starvedForInput {
                inputReplayCheckpoint = snapshot.machine.inputStarvationCheckpoint
                awaitingInput = true
                diagnostics = ""
                statusMessage = "Waiting for input…"
                selectedTab = .output
                return
            }
            awaitingInput = false
            inputReplayCheckpoint = nil
            switch snapshot.outcome {
            case .deadlock:
                selectedTab = .processes
            case .runtimeError, .timeLimitExceeded:
                selectedTab = .diagnostics
            default:
                break
            }
        }
    }

    private func apply(snapshot: SimulationSnapshot) {
        machine = snapshot.machine
        output = snapshot.output
        metrics = snapshot.metrics
        processes = snapshot.processes
        processorLoad = snapshot.processorLoad
        processorBusyTime = snapshot.processorBusyTime
        profile = snapshot.profile
        processorActivity = snapshot.processorActivity
        activityTraceTruncated = snapshot.activityTraceTruncated
        lastOutcome = snapshot.outcome
        if case .breakpoint(let line) = snapshot.outcome {
            breakpointHitCounts[line, default: 0] += 1
        }
        if let stoppedProcess = snapshot.machine.stoppedAtProcessID {
            selectedProcessID = stoppedProcess
        } else if selectedProcessID == nil {
            selectedProcessID = snapshot.processes.first(where: { $0.state != .terminated })?.id
        }
        diagnostics = snapshot.outcome.diagnosticText
        refreshDebuggerState()
    }

    func runSynchronously(breakpoints: Set<Int> = []) {
        if compiledProgram == nil || isSourceOutOfDate {
            guard compile() else { return }
        }
        guard let program = compiledProgram else { return }
        self.breakpoints = breakpoints
        let current = Machine(program: program, options: effectiveOptions)
        current.breakpoints = breakpoints
        current.collectProfile = true
        current.start()
        let outcome = current.run()
        let snapshot = SimulationSnapshot(
            machine: current,
            outcome: outcome,
            output: current.output,
            metrics: current.metrics,
            processes: current.status,
            processorLoad: current.processorLoad,
            processorBusyTime: current.processorBusyTime,
            profile: current.profile,
            processorActivity: current.processorActivity,
            activityTraceTruncated: current.activityTraceTruncated)
        apply(snapshot: snapshot)
        statusMessage = outcomeStatus(snapshot.outcome)
    }

    private func invalidateExecution(clearMachine: Bool) {
        // Drop the result of any run still in flight, so it cannot overwrite this state.
        operationID = UUID()
        cancellationToken?.cancel()
        cancellationToken = nil
        isRunning = false
        output = ""
        diagnostics = ""
        metrics = Metrics()
        processes = []
        processorLoad = []
        processorBusyTime = []
        profile = []
        processorActivity = []
        activityTraceTruncated = false
        lastOutcome = nil
        selectedProcessID = nil
        debuggerVariables = []
        debugChannelStates = []
        watchResults = []
        typedInput = ""
        inputReplayCheckpoint = nil
        awaitingInput = false
        stepAfterInput = false
        if clearMachine { machine = nil }
        if clearMachine { selectedProcessID = nil }
        if clearMachine { breakpointHitCounts = [:] }
    }

    private func writeSource(to url: URL) {
        do {
            try source.write(to: url, atomically: true, encoding: .utf8)
            fileURL = url
            documentName = url.lastPathComponent
            isDirty = false
            statusMessage = "Saved · \(url.lastPathComponent)"
        } catch {
            diagnostics = error.localizedDescription
            statusMessage = "Could not save source"
            selectedTab = .diagnostics
        }
    }

    private func format(error: Error) -> String {
        guard let error = error as? MPWinError else { return error.localizedDescription }
        var text = error.description
        let lineNumber = error.location.line
        let column = error.location.column
        let lines = source.components(separatedBy: .newlines)
        guard lineNumber > 0, lineNumber <= lines.count else { return text }
        let sourceLine = lines[lineNumber - 1]
        let safeColumn = max(1, min(column == 0 ? 1 : column, sourceLine.count + 1))
        let spaces = String(repeating: " ", count: safeColumn - 1)
        text += "\n\n\(lineNumber) │ \(sourceLine)\n    │ \(spaces)^"
        return text
    }

    private func maxUsedProcessorCount() -> Int {
        usedProcessorCount
    }

    private func outcomeStatus(_ outcome: RunOutcome) -> String {
        switch outcome {
        case .completed: return "Completed"
        case .breakpoint(let line): return "Breakpoint · line \(line)"
        case .timeLimitExceeded: return "Stopped · time alarm exceeded"
        case .deadlock: return "Stopped · deadlock detected"
        case .stepLimitReached: return "Step complete"
        case .cancelled: return "Stopped"
        case .runtimeError: return "Runtime error"
        }
    }
}

private extension RunOutcome {
    var diagnosticText: String {
        switch self {
        case .runtimeError(let message): return message
        case .deadlock:
            return "All currently live processes are blocked. Open Processes to inspect their wait states."
        case .timeLimitExceeded:
            return "The configured time alarm was reached before the program completed."
        default:
            return ""
        }
    }
}
#endif


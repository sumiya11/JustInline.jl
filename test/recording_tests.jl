@testset "Recording lifetimes" begin
    R64 = get_r64_domain()
    @test_throws ArgumentError slp_variable()
    @test_throws ArgumentError recorder_end()

    # Keep an old temporary across recordings, as delayed GC would do.
    recorder_start(R64)
    @test_throws ArgumentError recorder_start(R64)
    inputs = input_variables(10)
    delayed = inputs[1] + inputs[2]
    outputs = output_variables(1)
    outputs[1] = delayed
    p = recorder_end(outputs)
    @test delayed.ptr == C_NULL
    @test all(v -> v.ptr == C_NULL, inputs)
    @test isempty(JustInline._recording_variables)

    # Finalizing an old wrapper must not return its register to this recording.
    for _ in 1:25
        recorder_start(R64)
        x = input_variables(1)
        out = output_variables(1)
        finalize(delayed)
        GC.gc()
        @test_throws ArgumentError delayed + x[1]
        @test_throws ArgumentError delayed == x[1]
        out[1] = x[1] + x[1]
        q = recorder_end(out)
        @test apply(as_jit(q), as_object([object(3, R64)])) == as_object([object(6, R64)])
    end
    # Releasing the recording variables does not invalidate the recorded SLP.
    @test apply(as_jit(p), as_object([object(i, R64) for i in 1:10])) == as_object([object(3, R64)])

    recorder_start(R64)
    @test_throws ArgumentError recorder_end([delayed])
    @test isnothing(JustInline._recording_owner[])

    # A Julia exception during recording must release every temporary as well.
    @var v z
    held = Ref{Any}()
    fail = x -> begin
        held[] = x + x
        GC.gc()
        error("recording interrupted")
    end
    bad = System([JustInline.ScalarExpression(fail, (v,))]; variables=[v])
    tp = complex_domain(R64)
    @test_throws ErrorException JustInline._record_edge(bad, [], [], tp)
    @test held[].ptr == C_NULL
    @test isempty(JustInline._recording_variables)
    @test isnothing(JustInline._recording_owner[])

    interrupt = x -> (held[] = x + x; throw(InterruptException()))
    bad = System([JustInline.ScalarExpression(interrupt, (v,))]; variables=[v])
    @test_throws InterruptException JustInline._record_edge(bad, [], [], tp)
    @test held[].ptr == C_NULL
    @test isnothing(JustInline._recording_owner[])

    # Force collections inside expression evaluation and between native trackers.
    collect_during_recording = x -> (GC.gc(); x*x)
    H = System([JustInline.ScalarExpression(collect_during_recording, (v,)) - z];
               variables=[v], parameters=[z])
    for _ in 1:20
        @test track(H, [1]; from=[1], to=[4]) ≈ [2] atol=1e-10
        GC.gc()
        @test isempty(JustInline._recording_variables)
    end

    # Concurrent high-level calls must not interleave the global native recorder.
    simple = System([v^2-z]; variables=[v], parameters=[z])
    tasks = [Threads.@spawn track(simple, [1]; from=[1], to=[4]) for _ in 1:8]
    @test all(x -> isapprox(x, [2]; atol=1e-10), fetch.(tasks))
end

@testset "Record, transform, JIT, apply" begin
  f1(x,y) = 3*x*y + 8*(x+y)
  R64 = get_r64_domain()
  recorder_start(R64)
  in_ = input_variables(2)
  out = output_variables(1)
  out[1] = f1(in_[1], in_[2])
  p = recorder_end(out)
  q = use_fma(p)
  f2 = as_jit(q)
  v = as_object([object(1, R64), object(2, R64)])
  @test apply(f2, v) == as_object([object(30, R64)])
end

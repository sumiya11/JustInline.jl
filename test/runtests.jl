using JustInline
using Test

@testset "JustInline.jl" begin
  @testset "Integration tests" begin
    include("integration_tests.jl")
    include("recording_tests.jl")
    include("highlevel_tests.jl")
  end
end

@testset "High-level parameter tracking" begin
    @var v[1:2] z[1:2]
    F(x) = [x[1]^3, x[2]^3, x[1]*x[2]]
    H = System(F(v)[1:2] .- z; variables=v, parameters=z)
    x0 = ComplexF64[1, 1]
    x = copy(x0)
    V = [[1, 1], [-1+im, -1-im], [-1-im, -1+im], [1, 1]]
    for (a, b) in zip(V[1:3], V[2:4])
        before = copy(x)
        y = track(H, x; from=a, to=b)
        @test x == before # The caller decides whether to mutate x.
        @test F(y)[1:2] ≈ b atol=1e-10
        x .= y
    end
    @test x ≈ [cis(2pi/3), cis(-2pi/3)] atol=1e-10
    @test maximum(abs.(x-x0)) > 1
    @test F(x) ≈ F(x0) atol=1e-10
    for (a, b) in zip(reverse(V)[1:3], reverse(V)[2:4])
        x .= track(H, x; from=a, to=b)
    end
    @test x ≈ x0 atol=1e-10

    @var u p q
    nonlinear = System([u - p^2]; variables=[u], parameters=[p])
    @test track(nonlinear, [1]; from=[1], to=[2im]) ≈ [-4] atol=1e-10
    # Mix integer, rational and complex constants, unary minus, division and ^0.
    affine = System([-(1+2im)*u/2 + u^0/4 - p]; variables=[u], parameters=[p])
    @test track(affine, [1]; from=[-1//4-im], to=[-5//4-3im]) ≈ [3] atol=1e-10
    ordered = System([u+q-p, u-q-z[1]]; variables=[q,u], parameters=[z[1],p])
    @test track(ordered, [1,1]; from=[0,2], to=[2,4]) ≈ [1,3] atol=1e-10
    stationary = System([u^2-1]; variables=[u])
    input = [1.0]
    @test track(stationary, input; from=[], to=[]) == input
    @test track(stationary, input; from=[], to=[]) !== input

    @test_throws ArgumentError System([u-p]; variables=[u])
    @test_throws ArgumentError System([u-p]; variables=[u], parameters=[u,p])
    @test_throws ArgumentError System([u,u]; variables=[u])
    @test_throws ArgumentError System([u+Inf]; variables=[u])
    @test_throws ArgumentError u^(-1)
    @test_throws DimensionMismatch track(H, [1]; from=[1,1], to=[2,2])
    @test_throws DimensionMismatch track(H, x0; from=[1], to=[2])
    @test_throws ArgumentError track(H, [0,0]; from=[1,1], to=[2,2])
    @test_throws ArgumentError track(H, x0; from=[1,1], to=[NaN,1])
    @test_throws ArgumentError track(H, x0; from=[1,1], to=[2,2], tol=0)

    # A bad input must not disturb later native recording/tracking.
    @test track(nonlinear, [1]; from=[1], to=[2]) ≈ [4] atol=1e-10
end

@testset "Deep symbolic expressions" begin
    @var x p
    n = 50_000
    expanded = foldl(+, (x for _ in 1:n); init=0)
    H = System([expanded - p]; variables=[x], parameters=[p])
    @test JustInline._values(H, [2], [2n]) == [0]
    @test sprint(show, expanded) == repeat("+(", n) * "0" * repeat(", x)", n)
    @test_throws ArgumentError System([expanded - p]; variables=[x])
    @test_throws ArgumentError System([expanded + Inf]; variables=[x])

    # Right-deep, noncommutative expressions also preserve argument order.
    nested = foldl((s, _) -> x - s, 1:n+1; init=0)
    @test JustInline._values(System([nested]; variables=[x]), [2], []) == [2]
    @test sprint(show, nested) == repeat("-(x, ", n+1) * "0" * repeat(")", n+1)
    powered = System([expanded^2/2 - p + expanded^0]; variables=[x], parameters=[p])
    @test JustInline._values(powered, [2], [2n^2]) == [1]
end

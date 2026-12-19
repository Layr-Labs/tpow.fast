"""Count full-domain local encodings under an iid uniform weight model."""
from math import comb
from fractions import Fraction

width = 4096
alphabet = 256


def union_bound(groups, inputs):
    lanes = 4 * groups
    capacity = 2 * groups
    # Finite differences at the origin and a single residual witness.
    max_witness = lanes**2 * 255 * (1 + 128 * inputs)
    certificates = 511**(lanes * inputs) * (2 * max_witness + 1)**lanes
    # Either the row has <= capacity nonzeros, or the witness fixes
    # at least one of the selected coefficients.
    affine = sum(comb(inputs, i) * 255**i for i in range(capacity + 1))
    other = 6**groups * alphabet**(capacity - 1)
    row_bound = Fraction(affine + other, alphabet**inputs)
    return width**inputs * certificates * row_bound**width


def main():
    total = Fraction()
    best = Fraction()
    for groups in range(1, 9):
        # Even with free encoding, 10% more throughput needs k/(2g) >= 1.1.
        inputs = (11 * groups + 4) // 5
        bound = union_bound(groups, inputs)
        total += bound
        best = max(best, Fraction(inputs - 1, 2 * groups))
        bits = (bound.denominator // bound.numerator).bit_length() - 1
        print(f"groups={groups} inputs={inputs} probability <= 2^-{bits}")
    assert total < Fraction(1, 2**7100)
    assert best == Fraction(13, 12)
    print(f"iid uniform matrix only, best remaining ideal ratio {best}")


if __name__ == "__main__":
    main()

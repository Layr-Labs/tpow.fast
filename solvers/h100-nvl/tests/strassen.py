"""Exact lower bounds for one-level Strassen with signed byte products."""
from itertools import combinations, product


def split(x):
    carry = (x + 128) // 256
    low = x - 256 * carry
    folded = low + 128 * carry
    assert -128 <= low <= 127 and -128 <= folded <= 127
    return low, carry, folded


def left(a, b, c, d):
    return (a+d, c+d, a, d, a+b, c-a, b-d)


def right(e, f, g, h):
    return (e+h, e, f-h, g-e, h, e+f, g+h)


def combine(m):
    p, q, r, s, t, u, v = m
    return (p+s-t+v, r+t, q+s, p-q+r+u)


def target(x, y):
    a, b, c, d = x
    e, f, g, h = y
    return (a*e+b*g, a*f+b*h, c*e+d*g, c*f+d*h)


def samples(transform):
    # Unit coordinates plus a single isolated overflow for each sum/difference.
    vectors = [tuple(int(i == j) for j in range(4)) for i in range(4)]
    carries = []
    for i in range(7):
        witness = next((x for x in product((0, -100, 100), repeat=4)
                        if [split(v)[1] for v in transform(*x)] ==
                        [int(i == j) for j in range(7)]), None)
        if witness:
            carries.append(i)
            vectors.append(witness)
    assert len(vectors) == 9
    # Project each carry to its linear form / 256. Scale the map by
    # 256 to keep every check integral. Columns 0..3 are the raw inputs.
    data = [x + tuple(split(t)[0] for t in transform(*x)) for x in vectors]
    for j in range(4):
        for col in range(11):
            value = 256 * data[j][col]
            for i, row in zip(carries, data[4:]):
                delta = row[col] - sum(row[k]*data[k][col] for k in range(4))
                value += data[j][4+i] * delta
            assert value == (0 if col-4 in carries else 256 * data[j][col])
    return vectors, carries


def residual(x, y, mask):
    a, b = left(*x), right(*y)
    partial = combine([split(s)[0] * split(t)[0] if mask >> i & 1 else 0
                       for i, (s, t) in enumerate(zip(a, b))])
    return tuple(c-d for c, d in zip(target(x, y), partial))


def rank(rows, prime=101):
    basis = {}
    for row in rows:
        row = [x % prime for x in row]
        for j in sorted(basis):
            if row[j]:
                row = [(a - row[j]*b) % prime for a, b in zip(row, basis[j])]
        if any(row):
            pivot = next(i for i, x in enumerate(row) if x)
            inv = pow(row[pivot], -1, prime)
            basis[pivot] = [(x*inv) % prime for x in row]
    return len(basis)


def wedge(table):
    # Wedge the four output coordinates with each basis vector in turn.
    return rank([[v[i]*(j == k) - v[j]*(i == k)
                  for v in row for i, j in combinations(range(4), 2)]
                 for row in table for k in range(4)])


def check():
    for s, t in product(range(-256, 256), repeat=2):
        a, u, f = split(s)
        b, v, g = split(t)
        assert s*t == a*b + 256*(u*g + f*v), (s, t)
    print("ok 262144 signed 9-bit products")

    lefts, a = samples(left)
    rights, b = samples(right)
    assert set(a) | set(b) == set(range(7))
    for x, y in product(lefts, rights):
        assert combine([s*t for s, t in zip(left(*x), right(*y))]) == target(x, y)
    assert rank([[0, 0], [3, 5], [6, 10]]) == 1
    assert rank([[0, 3], [3, 5]]) == 2
    assert wedge([[(1, 2, 3, 4)]]) == 3
    minimum = [100] * 8
    for mask in range(128):
        table = [[residual(x, y, mask) for y in rights] for x in lefts]
        ranks = wedge(table), wedge(list(zip(*table)))
        r = max(ranks)
        count = mask.bit_count()
        # Projection onto the ordinary 2x2 product gives a second bound of 7.
        minimum[count] = min(minimum[count], max(7, (r+2)//3))
    assert ranks == (29, 29) and minimum == [7, 7, 7, 7, 7, 8, 9, 10]
    print("ok 128 subsets, residual lower bounds by size:", minimum)
    print("full residual wedge rank mod 101:", r)


if __name__ == "__main__":
    check()

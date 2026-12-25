"""Read the first and last bytes of a file given as an argument."""

from std.sys import argv

from io_uring import FileRange, PositionedReader


def main() raises:
    var args = argv()
    guard len(args) == 2 else:
        raise Error("usage: read_ranges.mojo FILE")
    var reader = PositionedReader()
    with open(args[1], "r") as file:
        var size = Int(file.seek(0, 2))
        var n = min(size, 8)

        # One allocation per range, returned in request order.
        ref [head, tail] = reader.read_many_exact_at(
            file, [FileRange(0, n), FileRange(size - n, n)]
        )
        print("read", len(head), "+", len(tail), "bytes with", reader.method())

        # Or fill storage you already own.
        var buffer = List[UInt8](length=n, fill=0)
        reader.read_into_at(file, 0, Span(buffer))
        print("same bytes:", buffer == head)

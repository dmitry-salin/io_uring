from io_uring.buf import Buf


def stale(var buf: Buf):
    var data = buf.data()
    _ = buf^.into_index()
    print(data[0])


def main():
    pass

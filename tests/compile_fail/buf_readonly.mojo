from io_uring.buf import Buf


def write(buf: Buf):
    var data = buf.data()
    data[0] = 1


def main():
    pass

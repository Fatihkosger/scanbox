import Foundation
import Darwin

/// High-throughput TCP connect scanner built on non-blocking sockets + poll(2).
/// Works without root; a refused connection still proves the host is alive.
enum TCPScanner {
    enum State: Sendable {
        case open
        case closed      // RST received → host alive, port closed
        case filtered    // timeout
        case unreachable // host/network unreachable
    }

    struct Probe: Sendable {
        let ip: UInt32
        let port: UInt16
    }

    /// Blocking. Calls `onResult` from the scanning thread for every probe.
    static func scan(_ probes: [Probe], concurrency: Int, timeout: Double,
                     cancel: CancelFlag, onResult: (Probe, State) -> Void) {
        guard !probes.isEmpty else { return }
        let maxInFlight = max(8, min(concurrency, NetworkInfo.currentFileLimit() - 64))

        struct InFlight {
            let fd: Int32
            let probe: Probe
            let deadline: Double
        }

        var inFlight: [InFlight] = []
        inFlight.reserveCapacity(maxInFlight)
        var pollfds: [pollfd] = []
        pollfds.reserveCapacity(maxInFlight)
        var next = 0
        var retryQueue: [Probe] = []
        var limit = maxInFlight

        func finish(_ index: Int, _ state: State) {
            let item = inFlight[index]
            close(item.fd)
            inFlight.swapAt(index, inFlight.count - 1)
            inFlight.removeLast()
            onResult(item.probe, state)
        }

        func start(_ probe: Probe) -> Bool {
            let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
            if fd < 0 {
                // Out of descriptors: retry later with a smaller window.
                retryQueue.append(probe)
                limit = max(8, inFlight.count - 16)
                return false
            }
            _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
            var one: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            // Abortive close (RST) so we don't pile up TIME_WAIT sockets during big scans.
            var lingerValue = linger(l_onoff: 1, l_linger: 0)
            setsockopt(fd, SOL_SOCKET, SO_LINGER, &lingerValue, socklen_t(MemoryLayout<linger>.size))

            var address = IPv4.sockaddr(probe.ip, port: probe.port)
            let rc = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if rc == 0 {
                close(fd); onResult(probe, .open); return true
            }
            let err = errno
            switch err {
            case EINPROGRESS:
                inFlight.append(InFlight(fd: fd, probe: probe, deadline: monotonicNow() + timeout))
            case ECONNREFUSED:
                close(fd); onResult(probe, .closed)
            case EMFILE, ENFILE, ENOBUFS, EADDRNOTAVAIL, EAGAIN:
                close(fd)
                retryQueue.append(probe)
                limit = max(8, inFlight.count - 16)
                return false
            default:
                close(fd); onResult(probe, .unreachable)
            }
            return true
        }

        while (next < probes.count || !retryQueue.isEmpty || !inFlight.isEmpty) && !cancel.isCancelled {
            // Fill the window.
            while inFlight.count < limit {
                if !retryQueue.isEmpty {
                    if !start(retryQueue.removeFirst()) { break }
                } else if next < probes.count {
                    let probe = probes[next]; next += 1
                    if !start(probe) { break }
                } else { break }
            }
            if inFlight.isEmpty {
                if next >= probes.count && retryQueue.isEmpty { break }
                usleep(20_000)
                limit = min(maxInFlight, limit + 8)
                continue
            }

            pollfds.removeAll(keepingCapacity: true)
            for item in inFlight { pollfds.append(pollfd(fd: item.fd, events: Int16(POLLOUT), revents: 0)) }
            let ready = poll(&pollfds, nfds_t(pollfds.count), 20)
            let now = monotonicNow()

            // Iterate backwards because finish() swap-removes.
            var index = inFlight.count - 1
            while index >= 0 {
                let revents = ready > 0 ? pollfds[index].revents : 0
                if revents != 0 {
                    var soError: Int32 = 0
                    var len = socklen_t(MemoryLayout<Int32>.size)
                    getsockopt(inFlight[index].fd, SOL_SOCKET, SO_ERROR, &soError, &len)
                    switch soError {
                    case 0: finish(index, .open)
                    case ECONNREFUSED: finish(index, .closed)
                    case ETIMEDOUT: finish(index, .filtered)
                    default: finish(index, .unreachable)
                    }
                } else if now >= inFlight[index].deadline {
                    finish(index, .filtered)
                }
                index -= 1
            }
            if limit < maxInFlight { limit = min(maxInFlight, limit + 4) }
        }

        for item in inFlight { close(item.fd) }
    }
}

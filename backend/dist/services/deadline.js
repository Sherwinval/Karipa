/** Bound the entire operation, including response bodies and providers ignoring abort. */
export async function withinDeadline(operation, milliseconds) {
    let timer;
    try {
        return await Promise.race([
            operation,
            new Promise((_, reject) => {
                timer = setTimeout(() => reject(new DOMException('Operation timed out', 'TimeoutError')), Math.max(0, milliseconds));
            }),
        ]);
    }
    finally {
        clearTimeout(timer);
    }
}

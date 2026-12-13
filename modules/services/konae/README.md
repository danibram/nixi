# Upgrading the Kernel

Keep both options off on the 0.19.0 host. Schedule the first change of port ownership as maintenance. Save the previous generation and image, verify a restore and rehearse the exact pair of image digests on a disposable volume. The old version can require users to sign in again.

On a staging host with the new image, set `services.podman-services.konae.socketActivation = true;`. Run `just diff` for that host. Check that the generated unit starts Podman with one preserved descriptor, that the runtime supports descriptor passing and that the container accepts FD 3 on the configured loopback address. Keep the socket unit running during service restarts.

Run the 30-cycle traffic drill through Caddy and Podman with a test app. Keep an existing session, queue a unique mutation during every restart and read back all rows. Reject the change on a failed response, a duplicate, a missing row or a p95 of three seconds or more. Check that only one Kernel owns the volume. Rehearse the reverse transition too. A direct binary drill alone cannot qualify this supervisor.

For independent editor updates set `editorDir` to an absolute directory outside the data and copy trees. Install the verified editor there before enabling the mount. Use Konae's editor installer for subsequent updates and rollbacks. Keep the mounted directory itself in place and the preceding assets readable by UID 10001. Check both versions against the running Kernel and confirm that the container ID stays unchanged.

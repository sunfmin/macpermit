# A guard outside the tool gives the admin right back

The owner is a standard user, and Privileges.app makes them an administrator for minutes. The tool gives that up at the end of a run, also after an error or a signal. It cannot after `kill -9`.

So before it asks for the right it starts a guard: a shell in a process group of its own that waits on a pipe from the tool. When the tool has given the right up it says so there. When the pipe closes without that word, however the tool ended, the guard runs `PrivilegesCLI --remove`.

A user who was an administrator before the run is left one: no guard is started and nothing is removed.

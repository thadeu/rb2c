# Security

Do not build code that you do not trust: `rb2c build` loads the libraries that the app requires, to find their files.

The file that it makes is not encrypted, so who has it can read what is inside. `rb2c audit` finds the secrets before the build.

To report a problem in private, use **Security > Report a vulnerability** on GitHub. Please do not open an issue for it.

A program that crashes, or that reads memory that is not its own, because of the C that rb2c wrote is a security problem.

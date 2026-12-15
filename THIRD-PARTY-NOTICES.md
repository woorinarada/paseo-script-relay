# Third-party notices

The project-owned Provider, helpers, installer, tests and newly written public
documentation are MIT licensed. No upstream SDK implementation, Desktop bundle,
private deployment skill, credential, or model runtime is included in the source
or release ZIP. The small registration entry follows the public SDK interface.

Development dependencies retain their own licenses:

| Package | Pinned version | License |
| --- | --- | --- |
| @getpaseo/plugin | 0.21.3 | Apache-2.0 |
| @types/node | 20.19.43 | MIT |
| typescript | 5.9.3 | Apache-2.0 |
| zod | 4.6.7 | MIT |

The installed development dependency metadata was inspected, including transitive
Paseo/client/protocol/relay and ACP packages (Apache-2.0), MIT packages, semver
(ISC), and tweetnacl (Unlicense). These dependency implementations are not
redistributed; installing dependencies retains their packaged license notices.
MIT here does not relicense them. Paseo supplies the SDK runtime when loading a
plugin. Codex and Paseo must be obtained separately under their own terms.

References: [Paseo license](https://github.com/getpaseo/paseo/blob/main/LICENSE),
[SDK package](https://www.npmjs.com/package/@getpaseo/plugin),
[TypeScript](https://github.com/microsoft/TypeScript/blob/main/LICENSE.txt),
[Zod](https://github.com/colinhacks/zod/blob/main/LICENSE).

The public CHAT-RELAY prompt is an original description of this project's
protocol. The private deployment's skill and its history were not copied.
This is an independent integration, not an official OpenAI or Paseo product.

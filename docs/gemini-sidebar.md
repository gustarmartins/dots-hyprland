# Gemini in Super+A

Open Super+A, select AI, and enter `/gemini` for the in-panel guide. Select `/model gemini-4-hydrogen` for everyday work on a free or paid API project, or `/model gemini-4-neon` for deeper reasoning on a paid API project. Both use the existing Gemini key set with `/key`. An existing model choice is preserved. Hydrogen is the default for a fresh profile.

## Interactive requests

| To | Enter |
| --- | --- |
| Set reasoning effort | `/thinking low`, `medium`, `high`, or `xhigh`. The initial setting is high. |
| Ask about media or a document | `/attach /absolute/path` and send a question. Google receives the selected file. Video processing can take time. Uploaded file references expire according to the Gemini Files API. |
| Ground an answer | `/tool search`, `/tool maps`, or `/tool urls`. Put locations or public URLs in the question. |
| Run provider-side calculations | `/tool code` |
| Use plain chat | `/tool none` |
| Return JSON | `/options {"generationConfig":{"responseMimeType":"application/json","responseJsonSchema":{"type":"object","properties":{"answer":{"type":"string"}},"required":["answer"]}}}` |
| Search an existing file store | `/options {"tools":[{"fileSearch":{"fileSearchStoreNames":["fileSearchStores/YOUR-STORE"]}}]}` |
| Configure native function calls | Supply `tools` with `functionDeclarations` in `/options`. When the model requests calls, inspect the names and arguments, then use `/respond [{"result":"…"}]` with one result per call in the original order. |
| Inspect or reset advanced options | `/options` displays the current request overrides. `/options {}` clears them. Choosing a tool explicitly clears custom tool declarations. |

Request overrides apply to Gemini 4 chat during the current shell session. The provider validates combinations and account access. The token indicator shows the latest request's total, prompt, answer, thinking and cached input. Cached input is already counted in prompt usage. Each model shares 1,048,576 tokens across input and output. A synchronous response can generate up to 65,536 tokens. API tier, rate limits and tool pricing depend on the project. [Hydrogen model reference](https://aistudio.google.com/docs/models/gemini-4-hydrogen) · [Neon model reference](https://aistudio.google.com/docs/models/gemini-4-neon)

Super+A uses streaming GenerateContent and the Files API. The separate Google Batch and Interactions APIs provide offline jobs and background long-output requests. Local computer-use automation and file-store administration require their own clients. Gemini 4 provides implicit caching. Both models produce text, including text responses to audio or video input. [Hydrogen migration and usage](https://aistudio.google.com/docs/whats-new-gemini-4-hydrogen) · [Neon migration and usage](https://aistudio.google.com/docs/whats-new-gemini-4-neon)

Super+I → AI features controls online access. Off and Local only also stop the Gemini translation and wallpaper helpers before they read a key or send data.

The sidebar transport uses Python 3 and `requests` (Arch package `python-requests`). Translation and opt-in wallpaper categorization use Hydrogen by default. Their existing environment and positional model overrides take precedence.

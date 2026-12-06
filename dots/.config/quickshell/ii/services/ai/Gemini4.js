.pragma library

function supports(model) {
    return model === "gemini-4-hydrogen" || model === "gemini-4-neon";
}

const tools = {
    none: [], search: [{googleSearch: {}}], urls: [{urlContext: {}}],
    maps: [{googleMaps: {}}], code: [{codeExecution: {}}]
};

function parseOptions(text) {
    const options = JSON.parse(text);
    if (!options || typeof options !== "object" || Array.isArray(options))
        throw new Error("Use a JSON object, or {} to reset.");
    for (const key of Object.keys(options)) {
        if (!["generationConfig", "tools", "toolConfig", "safetySettings"].includes(key))
            throw new Error("Unknown chat option: " + key);
    }
    if ("tools" in options && !Array.isArray(options.tools))
        throw new Error("tools must be an array.");
    if ("generationConfig" in options) {
        const config = options.generationConfig;
        if (!config || typeof config !== "object" || Array.isArray(config))
            throw new Error("generationConfig must be an object.");
        for (const key of ["temperature", "topK", "topP", "thinkingConfig"]) {
            if (key in config) throw new Error("Unsupported override: " + key + ". Set reasoning with /thinking.");
        }
        if ("maxOutputTokens" in config && (!Number.isInteger(config.maxOutputTokens)
                || config.maxOutputTokens < 1 || config.maxOutputTokens > 65536))
            throw new Error("Synchronous output must be between 1 and 65,536 tokens.");
        if ("candidateCount" in config && config.candidateCount !== 1)
            throw new Error("The sidebar displays one candidate per turn.");
    }
    return options;
}

function buildBody(base, level, options) {
    const result = Object.assign({}, base, options);
    result.generationConfig = Object.assign({}, options.generationConfig, {
        thinkingConfig: {thinkingLevel: level.toUpperCase(), includeThoughts: true}
    });
    return result;
}

function responses(calls, text) {
    const values = JSON.parse(text);
    if (!Array.isArray(values) || values.length !== calls.length ||
            values.some(v => !v || typeof v !== "object" || Array.isArray(v)))
        throw new Error("Provide one JSON object per requested function, in order, inside an array.");
    return calls.map((call, i) => {
        const response = {name: call.name, response: values[i]};
        if (call.id) response.id = call.id;
        return {functionResponse: response};
    });
}

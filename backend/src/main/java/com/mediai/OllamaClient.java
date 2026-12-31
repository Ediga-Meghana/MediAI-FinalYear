package com.mediai;

import com.fasterxml.jackson.databind.*;
import java.net.URI;
import java.net.http.*;
import java.time.Duration;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.*;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;
import org.springframework.web.server.ResponseStatusException;

@Component
class OllamaClient {
    static final String MODEL = "llama3.2:3b";
    private static final Logger log = LoggerFactory.getLogger(OllamaClient.class);
    private final URI endpoint;
    private final ObjectMapper mapper;
    private final String keepAlive;
    private final HttpClient client = HttpClient.newBuilder()
            .connectTimeout(Duration.ofSeconds(3)).build();
    private record Key(String patient, UUID request) {}
    private final ConcurrentMap<Key, CompletableFuture<?>> active = new ConcurrentHashMap<>();
    private final ConcurrentMap<Key, Long> cancelled = new ConcurrentHashMap<>();

    OllamaClient(ObjectMapper mapper) {
        this(mapper, URI.create("http://127.0.0.1:11434/api/generate"), "10m");
    }

    @org.springframework.beans.factory.annotation.Autowired
    OllamaClient(ObjectMapper mapper,
                 @Value("${mediai.ollama.keep-alive:10m}") String keepAlive) {
        this(mapper, URI.create("http://127.0.0.1:11434/api/generate"), keepAlive);
    }

    OllamaClient(ObjectMapper mapper, URI endpoint) {
        this(mapper, endpoint, "10m");
    }

    OllamaClient(ObjectMapper mapper, URI endpoint, String keepAlive) {
        this.mapper = mapper;
        this.endpoint = endpoint;
        this.keepAlive = keepAlive;
    }

    void cancel(String patient, UUID request) {
        var key = new Key(patient, request);
        long now = System.nanoTime();
        cancelled.entrySet().removeIf(e -> e.getValue() < now);
        cancelled.put(key, now + Duration.ofMinutes(1).toNanos());
        var pending = active.get(key);
        if (pending != null) pending.cancel(true);
    }

    static ResponseStatusException invalid() {
        return new ResponseStatusException(HttpStatus.BAD_GATEWAY, "Invalid local assistant response.");
    }

    JsonNode generate(String patient, UUID requestId, String system, Map<String, ?> context,
                      Object format, Duration deadline, int tokens) {
        var key = new Key(patient, requestId);
        long requestStarted = System.nanoTime();
        boolean timingLogged = false;
        try {
            if (cancelled.containsKey(key)) throw new CancellationException();
            long payloadStarted = System.nanoTime();
            var body = Map.of("model", MODEL, "system", system,
                    "prompt", mapper.writeValueAsString(context), "stream", false,
                    "keep_alive", keepAlive,
                    "format", format, "options", Map.of("temperature", 0.2,
                    "num_predict", tokens, "num_ctx", 3072));
            String payload = mapper.writeValueAsString(body);
            long payloadBuildMs = elapsedMs(payloadStarted);
            HttpRequest request = HttpRequest.newBuilder(endpoint).timeout(deadline)
                    .header("Content-Type", "application/json")
                    .POST(HttpRequest.BodyPublishers.ofString(payload)).build();
            var pending = client.sendAsync(request, HttpResponse.BodyHandlers.ofString());
            if (active.putIfAbsent(key, pending) != null) {
                pending.cancel(true);
                throw new ResponseStatusException(HttpStatus.CONFLICT, "Request already running.");
            }
            if (cancelled.containsKey(key)) {
                active.remove(key, pending);
                pending.cancel(true);
                throw new CancellationException();
            }
            HttpResponse<String> response;
            try {
                response = pending.get(deadline.toMillis(), TimeUnit.MILLISECONDS);
            } finally {
                active.remove(key, pending);
                if (!pending.isDone()) pending.cancel(true);
            }
            if (response.statusCode() != 200) throw unavailable();
            JsonNode envelope = mapper.readTree(response.body());
            if (!envelope.path("done").asBoolean(false) || envelope.has("error")
                    || !envelope.path("response").isTextual()
                    || "length".equals(envelope.path("done_reason").asText())) throw invalid();
            JsonNode answer = mapper.reader().with(DeserializationFeature.FAIL_ON_TRAILING_TOKENS)
                    .readTree(envelope.get("response").textValue());
            if (answer == null || !answer.isObject()) throw invalid();
            log.info("assistant timing stage=ollama model={} keep_alive={} request_ms={} payload_build_ms={} model_load_ms={} prompt_eval_ms={} generation_ms={} prompt_tokens={} generated_tokens={}",
                    MODEL, keepAlive, elapsedMs(requestStarted), payloadBuildMs,
                    nanosMs(envelope, "load_duration"),
                    nanosMs(envelope, "prompt_eval_duration"),
                    nanosMs(envelope, "eval_duration"),
                    envelope.path("prompt_eval_count").asInt(-1),
                    envelope.path("eval_count").asInt(-1));
            timingLogged = true;
            return answer;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw unavailable();
        } catch (TimeoutException e) {
            throw new ResponseStatusException(HttpStatus.GATEWAY_TIMEOUT, "Local assistant timed out.");
        } catch (ExecutionException e) {
            // HttpClient can surface CompletableFuture.cancel() as an IOException wrapped
            // in ExecutionException. Keep the marker until this mapping is complete.
            if (cancelled.containsKey(key) || e.getCause() instanceof CancellationException)
                throw new ResponseStatusException(HttpStatus.REQUEST_TIMEOUT, "Cancelled.");
            if (e.getCause() instanceof HttpTimeoutException)
                throw new ResponseStatusException(HttpStatus.GATEWAY_TIMEOUT, "Local assistant timed out.");
            throw unavailable();
        } catch (CancellationException e) {
            throw new ResponseStatusException(HttpStatus.REQUEST_TIMEOUT, "Cancelled.");
        } catch (java.io.IOException e) {
            throw invalid();
        } finally {
            if (!timingLogged) {
                log.info("assistant timing stage=ollama model={} outcome=failed request_ms={}",
                        MODEL, elapsedMs(requestStarted));
            }
            cancelled.remove(key);
        }
    }

    private static long elapsedMs(long started) {
        return TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - started);
    }

    private static long nanosMs(JsonNode envelope, String field) {
        long nanos = envelope.path(field).asLong(-1);
        return nanos < 0 ? -1 : TimeUnit.NANOSECONDS.toMillis(nanos);
    }

    private static ResponseStatusException unavailable() {
        return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,
                "Local Ollama or llama3.2:3b is unavailable.");
    }
}

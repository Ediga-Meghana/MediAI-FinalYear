package com.mediai;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.sun.net.httpserver.HttpServer;
import java.net.*;
import java.time.Duration;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.*;
import static org.junit.jupiter.api.Assertions.*;
import org.springframework.web.server.ResponseStatusException;

class OllamaClientTest {
    private HttpServer server;
    private OllamaClient client;
    private final UUID id = UUID.randomUUID();
    private final CountDownLatch arrived = new CountDownLatch(1);
    private final CountDownLatch release = new CountDownLatch(1);
    private final AtomicReference<String> requestBody = new AtomicReference<>();

    @BeforeEach void start() throws Exception {
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        client = new OllamaClient(new ObjectMapper(),
                URI.create("http://127.0.0.1:" + server.getAddress().getPort() + "/api/generate"));
    }

    @AfterEach void stop() {
        release.countDown();
        server.stop(0);
    }

    private void respond(int status, String content, boolean stall) {
        server.createContext("/api/generate", exchange -> {
            try (exchange) {
                requestBody.set(new String(exchange.getRequestBody().readAllBytes(),
                        java.nio.charset.StandardCharsets.UTF_8));
                exchange.sendResponseHeaders(status,0);
                arrived.countDown();
                if (stall) {
                    try { release.await(5,TimeUnit.SECONDS); }
                    catch (InterruptedException e) { Thread.currentThread().interrupt(); }
                }
                exchange.getResponseBody().write(content.getBytes(java.nio.charset.StandardCharsets.UTF_8));
            }
        });
        server.start();
    }

    private int failure(Duration timeout) {
        return assertThrows(ResponseStatusException.class, () ->
                client.generate("synthetic",id,"test",Map.of(),"json",timeout,20)).getStatusCode().value();
    }

    @Test void offlineOrMissingModel() {
        respond(404, "model unavailable",false);
        assertEquals(503,failure(Duration.ofSeconds(3)));
    }

    @Test void malformedGeneration() {
        respond(200,"{\"done\":true,\"response\":\"not-json\"}",false);
        assertEquals(502,failure(Duration.ofSeconds(3)));
    }

    @Test void stalledResponseBodyTimesOut() {
        respond(200,"",true);
        assertEquals(504,failure(Duration.ofMillis(500)));
    }

    @Test void onlyOwnerCanCancel() throws Exception {
        respond(200,"",true);
        var request = CompletableFuture.supplyAsync(()->failure(Duration.ofSeconds(4)));
        assertTrue(arrived.await(2,TimeUnit.SECONDS));
        client.cancel("other",id);
        assertFalse(request.isDone());
        client.cancel("synthetic",id);
        assertEquals(408,request.get(2,TimeUnit.SECONDS));
    }

    @Test void cancellationArrivingBeforeGenerationIsRemembered() {
        client.cancel("synthetic",id);
        assertEquals(408,failure(Duration.ofSeconds(3)));
    }

    @Test void generationRequestsKeepTheExistingModelWarm() throws Exception {
        respond(200,"{\"done\":true,\"response\":\"{\\\"reply\\\":\\\"hello\\\"}\","
                + "\"load_duration\":1000000,\"prompt_eval_duration\":2000000,"
                + "\"eval_duration\":3000000,\"prompt_eval_count\":40,\"eval_count\":8}",false);
        var warmed = new OllamaClient(new ObjectMapper(),
                URI.create("http://127.0.0.1:"+server.getAddress().getPort()+"/api/generate"),"10m");
        assertEquals("hello",warmed.generate("synthetic",id,"test",Map.of("synthetic",true),
                "json",Duration.ofSeconds(3),180).path("reply").asText());
        assertTrue(requestBody.get().contains("\"keep_alive\":\"10m\""));
        assertTrue(requestBody.get().contains("\"num_ctx\":3072"));
        assertFalse(requestBody.get().contains("private patient"));
    }
}

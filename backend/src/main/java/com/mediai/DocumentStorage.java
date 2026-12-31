package com.mediai;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.*;
import javax.crypto.Cipher;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.scheduling.annotation.EnableScheduling;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.web.server.ResponseStatusException;

@Component
@EnableScheduling
class DocumentStorage {
    private final Path root;
    private final SecretKeySpec key;
    private final JdbcTemplate db;
    private final SecureRandom random = new SecureRandom();

    DocumentStorage(JdbcTemplate db,
            @Value("${mediai.documents.root:${user.home}/.mediai/sprint_documents}") String directory,
            @Value("${MEDIAI_DOCUMENT_KEY:}") String encoded) {
        this.db = db;
        root = Path.of(directory).toAbsolutePath().normalize();
        key = parseKey(encoded);
    }

    private static SecretKeySpec parseKey(String encoded) {
        try {
            byte[] bytes = Base64.getDecoder().decode(encoded);
            try {
                return bytes.length == 32 ? new SecretKeySpec(bytes, "AES") : null;
            } finally {
                Arrays.fill(bytes, (byte) 0);
            }
        } catch (IllegalArgumentException invalid) {
            return null;
        }
    }

    private Path path(String id) {
        if (!UUID.fromString(id).toString().equals(id)) throw new IllegalArgumentException();
        return root.resolve(id + ".bin");
    }

    private Cipher cipher(int mode, byte[] nonce, String owner, String id, String mime)
            throws GeneralSecurityException {
        if (key == null) throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,
                "Secure document storage is unavailable. Contact the administrator.");
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(mode, key, new GCMParameterSpec(128, nonce));
        cipher.updateAAD(("mediai:v1:" + owner + ":" + id + ":" + mime).getBytes(StandardCharsets.UTF_8));
        return cipher;
    }

    void save(String owner, String id, String mime, byte[] data) throws IOException, GeneralSecurityException {
        byte[] nonce = new byte[12];
        random.nextBytes(nonce);
        byte[] encrypted = cipher(Cipher.ENCRYPT_MODE, nonce, owner, id, mime).doFinal(data);
        ByteBuffer payload = ByteBuffer.allocate(12 + encrypted.length).put(nonce).put(encrypted).flip();
        Files.createDirectories(root);
        try (var channel = FileChannel.open(path(id), StandardOpenOption.CREATE_NEW, StandardOpenOption.WRITE)) {
            while (payload.hasRemaining()) channel.write(payload);
            channel.force(true);
        }
    }

    byte[] read(String owner, String id, String mime, int version) throws IOException, GeneralSecurityException {
        Path path = path(id);
        if (!Files.isRegularFile(path, LinkOption.NOFOLLOW_LINKS)) throw new IOException();
        int limit = (int) MedicalDocumentsApi.LIMIT + 28;
        byte[] data;
        try (var input = Files.newInputStream(path, LinkOption.NOFOLLOW_LINKS)) {
            data = input.readNBytes(limit + 1);
        }
        if (data.length > limit) throw new IOException();
        if (version == 0) return data;
        if (version != 1 || data.length < 28) throw new IOException();
        return cipher(Cipher.DECRYPT_MODE, Arrays.copyOf(data, 12), owner, id, mime)
                .doFinal(data, 12, data.length - 12);
    }

    void remove(String id) throws IOException {
        Path target = path(id);
        if (Files.isDirectory(target, LinkOption.NOFOLLOW_LINKS)) throw new IOException();
        Files.deleteIfExists(target);
    }

    // Only committed deletion requests. Never enumerate the document directory.
    @Scheduled(initialDelay = 60000, fixedDelay = 60000)
    void retryCleanup() {
        for (String id : db.queryForList("""
                SELECT document_id FROM document_cleanup
                ORDER BY attempts, requested_at LIMIT 100
                """, String.class)) {
            cleanup(id);
        }
    }

    void cleanup(String id) {
        try {
            if (db.queryForObject("SELECT COUNT(*) FROM medical_documents WHERE id=?", Integer.class, id) != 0) return;
            remove(id);
            db.update("DELETE FROM document_cleanup WHERE document_id=?", id);
        } catch (IOException | RuntimeException failed) {
            // A locked file or temporary outage leaves a durable request for retry.
            try {
                db.update("UPDATE document_cleanup SET attempts=attempts+1 WHERE document_id=?", id);
            } catch (RuntimeException unavailable) {
                // The original committed request survives database unavailability.
            }
        }
    }
}

package db.migration;

import org.flywaydb.core.api.migration.BaseJavaMigration;
import org.flywaydb.core.api.migration.Context;

import java.sql.Connection;
import java.sql.DatabaseMetaData;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Adds history-preserving medication detail and schedule versions.
 *
 * MySQL commits DDL statements independently. Every structural step is therefore
 * metadata-guarded so a retry can resume after a partial first attempt.
 */
public class V12__medication_schedule_versions extends BaseJavaMigration {
    private static final String SCHEDULES = "medication_schedules";
    private static final String MEDICATIONS = "medications";
    private static final String SUPPORTING_INDEX = "idx_med_schedules_medication_v12";

    @Override
    public void migrate(Context context) throws Exception {
        Connection connection = context.getConnection();
        requireTable(connection, MEDICATIONS);
        requireTable(connection, SCHEDULES);

        // Establish FK support before touching the legacy unique key. The new
        // index starts with medication_id, as required by MySQL's FK rules.
        ensureColumn(connection, MEDICATIONS, "archived_on", "DATE");
        ensureColumn(connection, SCHEDULES, "effective_from", "DATE");
        ensureColumn(connection, SCHEDULES, "effective_until", "DATE");
        ensureMedicationForeignKey(connection);
        ensureSupportingIndex(connection);
        dropLegacyUniqueMedicationTimeKey(connection);
        ensureMedicationForeignKey(connection);

        try (Statement statement = connection.createStatement()) {
            statement.executeUpdate("""
                UPDATE medication_schedules s
                   SET effective_from = (SELECT m.created_on FROM medications m WHERE m.id = s.medication_id)
                 WHERE effective_from IS NULL
                """);
        }

        ensureDetailVersionTable(connection);
        backfillInitialMedicationVersions(connection);
    }

    private static void ensureColumn(Connection connection, String table, String column, String type)
            throws SQLException {
        if (hasColumn(connection, table, column)) return;
        try (Statement statement = connection.createStatement()) {
            statement.execute("ALTER TABLE " + quote(connection, table) + " ADD COLUMN " + quote(connection, column) + " " + type);
        } catch (SQLException error) {
            // Another interrupted/restarted migration may have added it between
            // metadata check and DDL. Ignore only the now-present column case.
            if (!hasColumn(connection, table, column)) throw error;
        }
    }

    private static void ensureSupportingIndex(Connection connection) throws SQLException {
        for (Index index : indexes(connection, SCHEDULES).values()) {
            if (!index.unique && !index.columns.isEmpty()
                    && "medication_id".equalsIgnoreCase(index.columns.get(0))) return;
        }
        String name = SUPPORTING_INDEX;
        int suffix = 1;
        Map<String, Index> current = indexes(connection, SCHEDULES);
        while (current.containsKey(name.toLowerCase(Locale.ROOT))) name = SUPPORTING_INDEX + "_" + suffix++;
        try (Statement statement = connection.createStatement()) {
            statement.execute("CREATE INDEX " + quote(connection, name) + " ON " + quote(connection, SCHEDULES)
                    + " (" + quote(connection, "medication_id") + ")");
        } catch (SQLException error) {
            if (!hasSupportingIndex(connection)) throw error;
        }
        if (!hasSupportingIndex(connection)) {
            throw new SQLException("Could not establish a medication_id supporting index on medication_schedules");
        }
    }

    private static void dropLegacyUniqueMedicationTimeKey(Connection connection) throws SQLException {
        List<String> candidates = new ArrayList<>();
        String productName = connection.getMetaData().getDatabaseProductName().toLowerCase(Locale.ROOT);
        if (productName.equals("h2")) {
            candidates.addAll(h2LegacyUniqueConstraintNames(connection));
        } else {
            for (Index index : indexes(connection, SCHEDULES).values()) {
                if (index.unique && index.columns.size() == 2
                        && "medication_id".equalsIgnoreCase(index.columns.get(0))
                        && "scheduled_time".equalsIgnoreCase(index.columns.get(1))) {
                    candidates.add(index.name);
                }
            }
        }
        for (String name : candidates) {
            String sql = productName.contains("mysql") || productName.contains("mariadb")
                    ? "ALTER TABLE " + quote(connection, SCHEDULES) + " DROP INDEX " + quote(connection, name)
                    : "ALTER TABLE " + quote(connection, SCHEDULES) + " DROP CONSTRAINT " + quote(connection, name);
            try (Statement statement = connection.createStatement()) {
                statement.execute(sql);
            } catch (SQLException error) {
                // A concurrent/retried DDL may already have removed the key.
                if (indexes(connection, SCHEDULES).containsKey(name.toLowerCase(Locale.ROOT))) throw error;
            }
        }
        if (!hasSupportingIndex(connection)) {
            throw new SQLException("Medication schedule foreign-key support index is missing after legacy key removal");
        }
    }

    private static List<String> h2LegacyUniqueConstraintNames(Connection connection) throws SQLException {
        List<String> matches = new ArrayList<>();
        for (Index index : indexes(connection, SCHEDULES).values()) {
            if (index.unique && index.columns.size() == 2
                    && "medication_id".equalsIgnoreCase(index.columns.get(0))
                    && "scheduled_time".equalsIgnoreCase(index.columns.get(1))) {
                // H2 exposes a constraint's backing index as
                // CONSTRAINT_NAME_INDEX_N, while ALTER TABLE expects the
                // constraint name itself.
                String constraintName = index.name.replaceFirst("(?i)_INDEX_[0-9]+$", "");
                matches.add(constraintName);
            }
        }
        return matches;
    }

    private static void ensureDetailVersionTable(Connection connection) throws SQLException {
        if (hasTable(connection, "medication_detail_versions")) {
            for (String column : List.of("id", "medication_id", "name", "dose_label", "instructions", "effective_from", "effective_until")) {
                if (!hasColumn(connection, "medication_detail_versions", column)) {
                    throw new SQLException("Partial V12 table medication_detail_versions is missing column " + column
                            + "; stop and inspect before recovery");
                }
            }
            return;
        }
        String ddl = "CREATE TABLE medication_detail_versions ("
                + "id VARCHAR(36) PRIMARY KEY, "
                + "medication_id VARCHAR(36) NOT NULL, "
                + "name VARCHAR(120) NOT NULL, "
                + "dose_label VARCHAR(120) NOT NULL, "
                + "instructions VARCHAR(500) NOT NULL, "
                + "effective_from DATE NOT NULL, "
                + "effective_until DATE, "
                + "CONSTRAINT uq_med_detail_version_start UNIQUE (medication_id, effective_from), "
                + "CONSTRAINT fk_med_detail_version_medication FOREIGN KEY (medication_id) REFERENCES medications(id)"
                + ")";
        try (Statement statement = connection.createStatement()) {
            statement.execute(ddl);
        } catch (SQLException error) {
            if (!hasTable(connection, "medication_detail_versions")) throw error;
            ensureDetailVersionTable(connection);
        }
    }

    private static void backfillInitialMedicationVersions(Connection connection) throws SQLException {
        try (Statement statement = connection.createStatement()) {
            statement.executeUpdate("""
                INSERT INTO medication_detail_versions
                    (id, medication_id, name, dose_label, instructions, effective_from)
                SELECT m.id, m.id, m.name, m.dose_label, m.instructions, m.created_on
                  FROM medications m
                 WHERE NOT EXISTS (
                       SELECT 1 FROM medication_detail_versions v
                        WHERE v.medication_id = m.id AND v.effective_from = m.created_on
                 )
                """);
        }
    }

    private static void ensureMedicationForeignKey(Connection connection) throws SQLException {
        DatabaseMetaData metadata = connection.getMetaData();
        String actualScheduleTable = actualTableName(connection, SCHEDULES);
        try (ResultSet keys = metadata.getImportedKeys(catalog(connection), schema(connection), actualScheduleTable)) {
            while (keys.next()) {
                if (SCHEDULES.equalsIgnoreCase(keys.getString("FKTABLE_NAME"))
                        && MEDICATIONS.equalsIgnoreCase(keys.getString("PKTABLE_NAME"))
                        && "id".equalsIgnoreCase(keys.getString("PKCOLUMN_NAME"))
                        && "medication_id".equalsIgnoreCase(keys.getString("FKCOLUMN_NAME"))) return;
            }
        }
        throw new SQLException("Expected medication_schedules.medication_id foreign key is absent; migration stopped without changing constraints");
    }

    private static boolean hasSupportingIndex(Connection connection) throws SQLException {
        for (Index index : indexes(connection, SCHEDULES).values()) {
            if (!index.unique && !index.columns.isEmpty()
                    && "medication_id".equalsIgnoreCase(index.columns.get(0))) return true;
        }
        return false;
    }

    private static Map<String, Index> indexes(Connection connection, String table) throws SQLException {
        Map<String, Index> result = new LinkedHashMap<>();
        String actualTable = actualTableName(connection, table);
        if (actualTable == null) return result;
        try (ResultSet rows = connection.getMetaData().getIndexInfo(catalog(connection), schema(connection), actualTable, false, false)) {
            while (rows.next()) {
                if (!table.equalsIgnoreCase(rows.getString("TABLE_NAME"))) continue;
                String name = rows.getString("INDEX_NAME");
                String column = rows.getString("COLUMN_NAME");
                if (name == null || column == null) continue;
                String key = name.toLowerCase(Locale.ROOT);
                Index index = result.computeIfAbsent(key,
                        ignored -> new Index(name, !safeNonUnique(rows)));
                int ordinal = rows.getInt("ORDINAL_POSITION");
                while (index.columns.size() < ordinal) index.columns.add(null);
                index.columns.set(ordinal - 1, column);
            }
        }
        result.values().removeIf(index -> index.columns.contains(null));
        return result;
    }

    // ResultSet values cannot be read inside computeIfAbsent's lambda after it
    // advances, so this helper is called synchronously for the current row.
    private static boolean safeNonUnique(ResultSet rows) {
        try { return rows.getBoolean("NON_UNIQUE"); }
        catch (SQLException error) { throw new MetadataReadException(error); }
    }

    private static boolean hasColumn(Connection connection, String table, String column) throws SQLException {
        try (ResultSet rows = connection.getMetaData().getColumns(catalog(connection), schema(connection), null, null)) {
            while (rows.next()) if (table.equalsIgnoreCase(rows.getString("TABLE_NAME"))
                    && column.equalsIgnoreCase(rows.getString("COLUMN_NAME"))) return true;
        }
        return false;
    }

    private static boolean hasTable(Connection connection, String table) throws SQLException {
        return actualTableName(connection, table) != null;
    }

    private static String actualTableName(Connection connection, String table) throws SQLException {
        try (ResultSet rows = connection.getMetaData().getTables(catalog(connection), schema(connection), null, new String[]{"TABLE"})) {
            while (rows.next()) if (table.equalsIgnoreCase(rows.getString("TABLE_NAME"))) return rows.getString("TABLE_NAME");
        }
        return null;
    }

    private static void requireTable(Connection connection, String table) throws SQLException {
        if (!hasTable(connection, table)) throw new SQLException("Required V12 table is missing: " + table);
    }

    private static String catalog(Connection connection) throws SQLException { return connection.getCatalog(); }
    private static String schema(Connection connection) throws SQLException {
        if (connection.getMetaData().getDatabaseProductName().toLowerCase(Locale.ROOT).contains("mysql")) return null;
        try { return connection.getSchema(); } catch (SQLException | AbstractMethodError ignored) { return null; }
    }
    private static String quote(Connection connection, String identifier) throws SQLException {
        String quote = connection.getMetaData().getIdentifierQuoteString().trim();
        if (connection.getMetaData().getDatabaseProductName().equalsIgnoreCase("H2")) return identifier;
        if (quote.isEmpty()) return identifier;
        return quote + identifier.replace(quote, quote + quote) + quote;
    }

    private static final class Index {
        final String name;
        final boolean unique;
        final List<String> columns = new ArrayList<>();
        Index(String name, boolean unique) { this.name = name; this.unique = unique; }
    }

    private static final class MetadataReadException extends RuntimeException {
        MetadataReadException(SQLException cause) { super(cause); }
    }
}

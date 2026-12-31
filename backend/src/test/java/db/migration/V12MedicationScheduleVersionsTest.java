package db.migration;

import org.flywaydb.core.api.migration.Context;
import org.h2.jdbcx.JdbcDataSource;
import org.junit.jupiter.api.Test;

import java.lang.reflect.Proxy;
import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.Statement;

import static org.junit.jupiter.api.Assertions.*;

class V12MedicationScheduleVersionsTest {
    @Test
    void resumesAfterMysqlStylePartialColumnsAndPreservesForeignKeysAndHistory() throws Exception {
        JdbcDataSource source = dataSource();
        try (Connection connection = source.getConnection(); Statement sql = connection.createStatement()) {
            createLegacySchema(sql);
            sql.execute("INSERT INTO medications(id,patient_id,name,dose_label,instructions,active,created_on) "
                    + "VALUES ('m1','p1','Synthetic medicine','1 tablet','with water',TRUE,DATE '2026-01-01')");
            sql.execute("INSERT INTO medication_schedules(id,medication_id,scheduled_time) VALUES ('s1','m1',TIME '09:00:00')");
            sql.execute("INSERT INTO dose_logs(schedule_id,dose_date,status,recorded_at) "
                    + "VALUES ('s1',DATE '2026-01-02','TAKEN',TIMESTAMP '2026-01-02 09:01:00')");

            // Represents MySQL's durable DDL prefix after V12 failed while
            // dropping the legacy unique key: the original unique key and all
            // records remain, and the add-column statements already committed.
            sql.execute("ALTER TABLE medications ADD COLUMN archived_on DATE");
            sql.execute("ALTER TABLE medication_schedules ADD COLUMN effective_from DATE");
            sql.execute("ALTER TABLE medication_schedules ADD COLUMN effective_until DATE");
        }

        migrate(source);
        migrate(source); // A retry after an interrupted/failed Flyway attempt is safe.

        try (Connection connection = source.getConnection(); Statement sql = connection.createStatement()) {
            assertEquals(1, scalar(sql, "SELECT COUNT(*) FROM medications WHERE id='m1' AND name='Synthetic medicine'"));
            assertEquals(1, scalar(sql, "SELECT COUNT(*) FROM medication_schedules WHERE id='s1' AND scheduled_time=TIME '09:00:00'"));
            assertEquals(1, scalar(sql, "SELECT COUNT(*) FROM dose_logs WHERE schedule_id='s1' AND status='TAKEN'"));
            assertEquals(1, scalar(sql, "SELECT COUNT(*) FROM medication_detail_versions "
                    + "WHERE medication_id='m1' AND effective_from=DATE '2026-01-01' AND name='Synthetic medicine'"));
            assertEquals(1, scalar(sql, "SELECT COUNT(*) FROM medication_schedules "
                    + "WHERE id='s1' AND effective_from=DATE '2026-01-01'"));
            assertTrue(hasSupportingIndex(connection));
            assertFalse(hasLegacyUniqueIndex(connection));
            assertTrue(hasForeignKey(connection, "MEDICATION_SCHEDULES", "MEDICATION_ID", "MEDICATIONS", "ID"));
            assertTrue(hasForeignKey(connection, "DOSE_LOGS", "SCHEDULE_ID", "MEDICATION_SCHEDULES", "ID"));
        }
    }

    private static JdbcDataSource dataSource() {
        JdbcDataSource source = new JdbcDataSource();
        source.setURL("jdbc:h2:mem:v12migration;MODE=MySQL;DB_CLOSE_DELAY=-1");
        source.setUser("sa");
        return source;
    }

    private static void createLegacySchema(Statement sql) throws Exception {
        sql.execute("CREATE TABLE medications (id VARCHAR(36) PRIMARY KEY, patient_id VARCHAR(36) NOT NULL, "
                + "name VARCHAR(120) NOT NULL, dose_label VARCHAR(120) NOT NULL, instructions VARCHAR(500) NOT NULL, "
                + "active BOOLEAN NOT NULL, created_on DATE NOT NULL)");
        sql.execute("CREATE TABLE medication_schedules (id VARCHAR(36) PRIMARY KEY, medication_id VARCHAR(36) NOT NULL, "
                + "scheduled_time TIME NOT NULL, CONSTRAINT uq_schedule_med_time UNIQUE(medication_id, scheduled_time), "
                + "CONSTRAINT fk_schedule_med FOREIGN KEY(medication_id) REFERENCES medications(id))");
        sql.execute("CREATE TABLE dose_logs (schedule_id VARCHAR(36) NOT NULL, dose_date DATE NOT NULL, "
                + "status VARCHAR(12) NOT NULL, recorded_at TIMESTAMP NOT NULL, PRIMARY KEY(schedule_id,dose_date), "
                + "CONSTRAINT fk_dose_schedule FOREIGN KEY(schedule_id) REFERENCES medication_schedules(id))");
    }

    private static void migrate(JdbcDataSource source) throws Exception {
        try (Connection connection = source.getConnection()) {
            Context context = (Context) Proxy.newProxyInstance(Context.class.getClassLoader(), new Class<?>[]{Context.class},
                    (proxy, method, args) -> method.getName().equals("getConnection") ? connection : null);
            new V12__medication_schedule_versions().migrate(context);
        }
    }

    private static int scalar(Statement sql, String query) throws Exception {
        try (ResultSet rows = sql.executeQuery(query)) { assertTrue(rows.next()); return rows.getInt(1); }
    }

    private static boolean hasSupportingIndex(Connection connection) throws Exception {
        try (ResultSet rows = connection.getMetaData().getIndexInfo(null, "PUBLIC", "MEDICATION_SCHEDULES", false, false)) {
            while (rows.next()) if ("MEDICATION_SCHEDULES".equalsIgnoreCase(rows.getString("TABLE_NAME"))
                    && rows.getBoolean("NON_UNIQUE")
                    && "MEDICATION_ID".equalsIgnoreCase(rows.getString("COLUMN_NAME"))
                    && rows.getInt("ORDINAL_POSITION") == 1) return true;
        }
        return false;
    }

    private static boolean hasLegacyUniqueIndex(Connection connection) throws Exception {
        try (ResultSet rows = connection.getMetaData().getIndexInfo(null, "PUBLIC", "MEDICATION_SCHEDULES", true, false)) {
            while (rows.next()) if ("MEDICATION_SCHEDULES".equalsIgnoreCase(rows.getString("TABLE_NAME"))
                    && !rows.getBoolean("NON_UNIQUE")
                    && "MEDICATION_ID".equalsIgnoreCase(rows.getString("COLUMN_NAME"))) return true;
        }
        return false;
    }

    private static boolean hasForeignKey(Connection connection, String table, String column,
                                         String parent, String parentColumn) throws Exception {
        try (ResultSet rows = connection.getMetaData().getImportedKeys(null, "PUBLIC", table.toUpperCase())) {
            while (rows.next()) if (table.equalsIgnoreCase(rows.getString("FKTABLE_NAME"))
                    && column.equalsIgnoreCase(rows.getString("FKCOLUMN_NAME"))
                    && parent.equalsIgnoreCase(rows.getString("PKTABLE_NAME"))
                    && parentColumn.equalsIgnoreCase(rows.getString("PKCOLUMN_NAME"))) return true;
        }
        return false;
    }
}

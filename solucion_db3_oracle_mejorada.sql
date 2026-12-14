/*
  DB3 - Sistema de Gestión de Atenciones Médicas (Oracle PL/SQL)

  EJECUCIÓN
  1. Crear el usuario del proyecto (si todavía no existe).
  2. Conectarse con ese usuario y ejecutar anexo1_tablas_datos.sql.
  3. Ejecutar este archivo en SQL Developer con F5.

  Usuario de ejemplo (ejecutar como SYS/SYSTEM y reemplazar las iniciales):

  CREATE USER C##EVA3_WWW_XXX_YYY_ZZZ
    IDENTIFIED BY "Clave_Segura_123"
    DEFAULT TABLESPACE USERS
    TEMPORARY TABLESPACE TEMP
    QUOTA UNLIMITED ON USERS;

  GRANT CREATE SESSION, CREATE TABLE, CREATE VIEW, CREATE SEQUENCE,
        CREATE PROCEDURE, CREATE TRIGGER
  TO C##EVA3_WWW_XXX_YYY_ZZZ;

  No se necesitan los privilegios CREATE DATABASE LINK, CREATE SYNONYM,
  ALTER SESSION ni UNLIMITED TABLESPACE para este proyecto.
*/

SET SERVEROUTPUT ON;

/* 1. Preparar FECHA_REGISTRO sin referenciar una columna antes de crearla. */
DECLARE
    v_existe NUMBER;
BEGIN
    SELECT COUNT(*)
      INTO v_existe
      FROM USER_TAB_COLUMNS
     WHERE TABLE_NAME = 'ATENCION'
       AND COLUMN_NAME = 'FECHA_REGISTRO';

    IF v_existe = 0 THEN
        EXECUTE IMMEDIATE
            'ALTER TABLE ATENCION ADD (FECHA_REGISTRO TIMESTAMP)';
    END IF;

    EXECUTE IMMEDIATE
        'UPDATE ATENCION
            SET FECHA_REGISTRO = SYSTIMESTAMP
          WHERE FECHA_REGISTRO IS NULL';

    EXECUTE IMMEDIATE
        'ALTER TABLE ATENCION MODIFY (FECHA_REGISTRO DEFAULT SYSTIMESTAMP NOT NULL)';
END;
/

/* 2. Crear la secuencia desde el siguiente ATE_ID disponible. */
DECLARE
    v_inicio NUMBER;
    v_existe NUMBER;
BEGIN
    SELECT COUNT(*)
      INTO v_existe
      FROM USER_SEQUENCES
     WHERE SEQUENCE_NAME = 'SEQ_ATENCION';

    IF v_existe = 0 THEN
        SELECT NVL(MAX(ATE_ID), 0) + 1
          INTO v_inicio
          FROM ATENCION;

        IF v_inicio > 99999999 THEN
            RAISE_APPLICATION_ERROR(-20001, 'Se alcanzó el máximo de ATE_ID.');
        END IF;

        EXECUTE IMMEDIATE
            'CREATE SEQUENCE SEQ_ATENCION START WITH ' ||
            TO_CHAR(v_inicio, 'FM99999999') ||
            ' INCREMENT BY 1 MAXVALUE 99999999 NOCACHE NOCYCLE';
    END IF;
END;
/

/* 3. Devuelve 1 si el paciente existe y 0 si no existe. */
CREATE OR REPLACE FUNCTION fn_ExistePaciente (
    p_pac_run IN PACIENTE.PAC_RUN%TYPE
) RETURN NUMBER
IS
    v_existe NUMBER;
BEGIN
    SELECT COUNT(*)
      INTO v_existe
      FROM PACIENTE
     WHERE PAC_RUN = p_pac_run;

    RETURN CASE WHEN v_existe > 0 THEN 1 ELSE 0 END;
END fn_ExistePaciente;
/

/* 4. Calcula la edad cumplida. Para nacidos el 29/02, el aniversario
      en años no bisiestos se considera el 01/03. */
CREATE OR REPLACE FUNCTION fn_CalcularEdad (
    p_fecha_nacimiento IN PACIENTE.FECHA_NACIMIENTO%TYPE
) RETURN NUMBER
IS
BEGIN
    IF p_fecha_nacimiento IS NULL THEN
        RAISE_APPLICATION_ERROR(-20002, 'La fecha de nacimiento es obligatoria.');
    ELSIF TRUNC(p_fecha_nacimiento) > TRUNC(SYSDATE) THEN
        RAISE_APPLICATION_ERROR(-20003, 'La fecha de nacimiento no puede ser futura.');
    END IF;

    RETURN EXTRACT(YEAR FROM SYSDATE)
         - EXTRACT(YEAR FROM p_fecha_nacimiento)
         - CASE
               WHEN TO_CHAR(SYSDATE, 'MMDD') < TO_CHAR(p_fecha_nacimiento, 'MMDD')
               THEN 1 ELSE 0
           END;
END fn_CalcularEdad;
/

/* 5. Registra una atención y valida sus relaciones antes de insertar. */
CREATE OR REPLACE PROCEDURE sp_RegistrarAtencion (
    p_fecha_atencion IN ATENCION.FECHA_ATENCION%TYPE,
    p_med_run        IN ATENCION.MED_RUN%TYPE,
    p_pac_run        IN ATENCION.PAC_RUN%TYPE,
    p_esp_id         IN ATENCION.ESP_ID%TYPE,
    p_costo          IN ATENCION.COSTO%TYPE
)
IS
    v_ate_id ATENCION.ATE_ID%TYPE;
    v_existe NUMBER;
BEGIN
    IF p_fecha_atencion IS NULL THEN
        RAISE_APPLICATION_ERROR(-20010, 'La fecha de atención es obligatoria.');
    END IF;

    IF fn_ExistePaciente(p_pac_run) = 0 THEN
        RAISE_APPLICATION_ERROR(-20011, 'El paciente indicado no existe.');
    END IF;

    SELECT COUNT(*)
      INTO v_existe
      FROM MEDICO m
      JOIN ESPECIALIDAD_MEDICO em ON em.MED_RUN = m.MED_RUN
      JOIN ESPECIALIDAD e ON e.ESP_ID = em.ESP_ID
     WHERE m.MED_RUN = p_med_run
       AND e.ESP_ID = p_esp_id;

    IF v_existe = 0 THEN
        RAISE_APPLICATION_ERROR(-20012,
            'El médico o la especialidad no existen, o no están asociados.');
    END IF;

    v_ate_id := SEQ_ATENCION.NEXTVAL;

    INSERT INTO ATENCION (
        ATE_ID, FECHA_ATENCION, HR_ATENCION, COSTO,
        MED_RUN, ESP_ID, PAC_RUN
    ) VALUES (
        v_ate_id, TRUNC(p_fecha_atencion), TO_CHAR(SYSDATE, 'HH24:MI'),
        p_costo, p_med_run, p_esp_id, p_pac_run
    );

    DBMS_OUTPUT.PUT_LINE('Atención registrada. ID: ' || v_ate_id);
END sp_RegistrarAtencion;
/

/* 6. Consulta atenciones en un rango con ambos días extremos incluidos. */
CREATE OR REPLACE PROCEDURE sp_ConsultarAtenciones (
    p_fecha_inicio IN ATENCION.FECHA_ATENCION%TYPE,
    p_fecha_fin    IN ATENCION.FECHA_ATENCION%TYPE,
    p_resultado    OUT SYS_REFCURSOR
)
IS
BEGIN
    IF p_fecha_inicio IS NULL OR p_fecha_fin IS NULL THEN
        RAISE_APPLICATION_ERROR(-20020, 'Debe indicar ambas fechas.');
    ELSIF TRUNC(p_fecha_inicio) > TRUNC(p_fecha_fin) THEN
        RAISE_APPLICATION_ERROR(-20021, 'La fecha inicial supera la fecha final.');
    END IF;

    OPEN p_resultado FOR
        SELECT a.ATE_ID,
               a.FECHA_ATENCION,
               a.HR_ATENCION,
               a.COSTO,
               a.FECHA_REGISTRO,
               m.MED_RUN,
               m.PNOMBRE || ' ' || m.SNOMBRE || ' ' || m.APATERNO || ' ' || m.AMATERNO AS MEDICO,
               p.PAC_RUN,
               p.PNOMBRE || ' ' || p.SNOMBRE || ' ' || p.APATERNO || ' ' || p.AMATERNO AS PACIENTE,
               e.ESP_ID,
               e.NOMBRE AS ESPECIALIDAD
          FROM ATENCION a
          JOIN MEDICO m ON m.MED_RUN = a.MED_RUN
          JOIN PACIENTE p ON p.PAC_RUN = a.PAC_RUN
          JOIN ESPECIALIDAD e ON e.ESP_ID = a.ESP_ID
         WHERE a.FECHA_ATENCION >= TRUNC(p_fecha_inicio)
           AND a.FECHA_ATENCION < TRUNC(p_fecha_fin) + 1
         ORDER BY a.FECHA_ATENCION, a.HR_ATENCION, a.ATE_ID;
END sp_ConsultarAtenciones;
/

/* 7. Actualiza el sueldo base del médico indicado. */
CREATE OR REPLACE PROCEDURE sp_ActualizarSueldoMedico (
    p_med_run      IN MEDICO.MED_RUN%TYPE,
    p_nuevo_sueldo IN MEDICO.SUELDO_BASE%TYPE
)
IS
BEGIN
    IF p_nuevo_sueldo IS NULL OR p_nuevo_sueldo <= 0 THEN
        RAISE_APPLICATION_ERROR(-20030, 'El sueldo debe ser mayor que cero.');
    END IF;

    UPDATE MEDICO
       SET SUELDO_BASE = p_nuevo_sueldo
     WHERE MED_RUN = p_med_run;

    IF SQL%ROWCOUNT = 0 THEN
        RAISE_APPLICATION_ERROR(-20031, 'No existe el médico indicado.');
    END IF;

    DBMS_OUTPUT.PUT_LINE('Sueldo actualizado correctamente.');
END sp_ActualizarSueldoMedico;
/

/* 8. Vista simple con los datos necesarios para los reportes. */
CREATE OR REPLACE VIEW vw_AtencionesBasicas AS
SELECT ATE_ID, FECHA_ATENCION, MED_RUN, ESP_ID, COSTO
  FROM ATENCION;
/

/* 9. Vista diaria: incluye también especialidades sin atenciones (total 0). */
CREATE OR REPLACE VIEW vw_ReporteDiarioEspecialidad AS
SELECT e.ESP_ID,
       e.NOMBRE AS ESPECIALIDAD,
       COUNT(a.ATE_ID) AS TOTAL_ATENCIONES,
       NVL(SUM(a.COSTO), 0) AS COSTO_ACUMULADO
  FROM ESPECIALIDAD e
  LEFT JOIN vw_AtencionesBasicas a
    ON a.ESP_ID = e.ESP_ID
   AND a.FECHA_ATENCION >= TRUNC(SYSDATE)
   AND a.FECHA_ATENCION < TRUNC(SYSDATE) + 1
 GROUP BY e.ESP_ID, e.NOMBRE;
/

/* 10. Rechaza costos nulos, cero o negativos en INSERT y UPDATE. */
CREATE OR REPLACE TRIGGER trg_ValidarCostoAtencion
BEFORE INSERT OR UPDATE ON ATENCION
FOR EACH ROW
BEGIN
    IF :NEW.COSTO IS NULL OR :NEW.COSTO <= 0 THEN
        RAISE_APPLICATION_ERROR(-20040,
            'Operación rechazada: el costo debe ser mayor que cero.');
    END IF;
END trg_ValidarCostoAtencion;
/

/* 11. Trigger compuesto: actualiza los registros después del INSERT y evita
       ORA-04091 (tabla mutante), incluso en inserciones de varias filas. */
CREATE OR REPLACE TRIGGER trg_ActualizarFechaRegistro
FOR INSERT ON ATENCION
COMPOUND TRIGGER
    TYPE t_ids IS TABLE OF ATENCION.ATE_ID%TYPE INDEX BY PLS_INTEGER;
    v_ids   t_ids;
    v_total PLS_INTEGER := 0;

    AFTER EACH ROW IS
    BEGIN
        v_total := v_total + 1;
        v_ids(v_total) := :NEW.ATE_ID;
    END AFTER EACH ROW;

    AFTER STATEMENT IS
    BEGIN
        IF v_total > 0 THEN
            FORALL i IN 1 .. v_total
                UPDATE ATENCION
                   SET FECHA_REGISTRO = SYSTIMESTAMP
                 WHERE ATE_ID = v_ids(i);
        END IF;
    END AFTER STATEMENT;
END trg_ActualizarFechaRegistro;
/

/* 12. Demostración del reporte. */
SELECT *
  FROM vw_ReporteDiarioEspecialidad
 ORDER BY ESPECIALIDAD;

/* 13. Verificar que los objetos estén válidos y sin errores de compilación. */
SELECT OBJECT_NAME, OBJECT_TYPE, STATUS
  FROM USER_OBJECTS
 WHERE OBJECT_NAME IN (
       'FN_EXISTEPACIENTE', 'FN_CALCULAREDAD',
       'SP_REGISTRARATENCION', 'SP_CONSULTARATENCIONES',
       'SP_ACTUALIZARSUELDOMEDICO', 'VW_ATENCIONESBASICAS',
       'VW_REPORTEDIARIOESPECIALIDAD', 'TRG_VALIDARCOSTOATENCION',
       'TRG_ACTUALIZARFECHAREGISTRO', 'SEQ_ATENCION'
 )
 ORDER BY OBJECT_TYPE, OBJECT_NAME;

SELECT NAME, TYPE, LINE, POSITION, TEXT
  FROM USER_ERRORS
 WHERE NAME IN (
       'FN_EXISTEPACIENTE', 'FN_CALCULAREDAD',
       'SP_REGISTRARATENCION', 'SP_CONSULTARATENCIONES',
       'SP_ACTUALIZARSUELDOMEDICO', 'VW_ATENCIONESBASICAS',
       'VW_REPORTEDIARIOESPECIALIDAD', 'TRG_VALIDARCOSTOATENCION',
       'TRG_ACTUALIZARFECHAREGISTRO'
 )
 ORDER BY NAME, SEQUENCE;

/*
  PRUEBAS MANUALES (ejecutar por separado; usar ROLLBACK para deshacer DML):

  -- Registrar una atención (reemplazar por RUN válidos y asociados):
  BEGIN
      sp_RegistrarAtencion(TRUNC(SYSDATE), 3126425, 11574234, 900, 25000);
  END;
  /
  ROLLBACK;

  -- Consultar los últimos siete días:
  VARIABLE rc REFCURSOR;
  EXEC sp_ConsultarAtenciones(TRUNC(SYSDATE)-7, TRUNC(SYSDATE), :rc);
  PRINT rc;

  -- Actualizar sueldo (ejecutar con el usuario autorizado):
  SAVEPOINT prueba_sueldo;
  EXEC sp_ActualizarSueldoMedico(3126425, 900000);
  ROLLBACK TO prueba_sueldo;

  -- Debe fallar con ORA-20040:
  UPDATE ATENCION
     SET COSTO = 0
   WHERE ATE_ID = (SELECT MIN(ATE_ID) FROM ATENCION);
*/

/*
  CONTROL DE ACCESO AL PROCEDIMIENTO DE SUELDOS (configurar una vez):

  1. Como SYS/SYSTEM:
       CREATE ROLE ROL_ADMIN_CLINICA;

  2. Como propietario del esquema, después de crear el procedimiento:
       GRANT EXECUTE ON sp_ActualizarSueldoMedico TO ROL_ADMIN_CLINICA;

  3. Como SYS/SYSTEM:
       GRANT ROL_ADMIN_CLINICA TO USUARIO_ADMIN;

  Reemplazar USUARIO_ADMIN por la cuenta real del administrador. No otorgar
  EXECUTE a PUBLIC. El propietario del esquema conserva sus privilegios.
*/

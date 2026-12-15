# Adaptación de DB3 para Oracle FreeSQL

Esta carpeta contiene una variante para ejecutar la lógica del proyecto en [Oracle FreeSQL](https://freesql.com/), sin instalar Oracle ni configurar una instancia Cloud.

## Ejecución

1. Crea una cuenta gratuita en FreeSQL e inicia sesión. La plataforma asigna un esquema personal.
2. Abre el editor SQL y ejecuta el contenido de `anexo1_tablas_datos_freesql.sql` con la opción de ejecutar el script completo.
3. Cuando termine sin errores, ejecuta `db3_oracle_freesql.sql` del mismo modo.
4. Revisa el estado de los objetos y los errores de compilación con las consultas del final del segundo script.

**Orden obligatorio:** primero el anexo de tablas y datos; después el script principal.

## Cambios realizados

- El anexo ignora únicamente ORA-00942 al limpiar tablas inexistentes. Puede ejecutarse en un esquema vacío.
- Se conservan las 13 tablas y las 1.215 sentencias INSERT del anexo original.
- Las 1.610 expresiones de fecha dependientes de conversión implícita se envuelven en `TO_DATE(..., 'DD/MM/YYYY')` o `TO_DATE(..., 'DD-MM-YYYY')`, eliminando la dependencia de `NLS_DATE_FORMAT`.
- El script principal ya no contiene el comando de configuración de consola de SQL*Plus ni instrucciones de creación de usuarios que requieren SYS.
- Se mantienen las dos funciones, los tres procedimientos, las dos vistas, la secuencia y los dos triggers del proyecto.
- Las pruebas se ajustan al contexto FreeSQL. El procedimiento de consulta conserva su parámetro `SYS_REFCURSOR`; la prueba usa `DBMS_SQL.RETURN_RESULT` para devolverlo al cliente.

## Límite que FreeSQL no sustituye

FreeSQL asigna un esquema personal y no permite reproducir la administración del usuario común `C##EVA3_WWW_XXX_YYY_ZZZ`, ni demostrar la asignación de tablespaces, privilegios de sistema y roles desde `SYS`. Esta variante sirve para verificar la implementación SQL/PLSQL en Oracle real, pero no acredita por sí sola ese apartado administrativo de la pauta.

La versión original de los scripts permanece intacta en la raíz del repositorio.

## Consideraciones

- El anexo borra y reconstruye únicamente las 13 tablas del proyecto. No lo ejecutes de nuevo después de cargar información que quieras conservar.
- La secuencia `SEQ_ATENCION` se crea desde el máximo `ATE_ID` disponible; si ya existe, se conserva.
- La adaptación fue revisada estáticamente. No se afirma que haya sido compilada en una sesión real de FreeSQL: esa ejecución requiere el esquema personal que crea el usuario en la plataforma.

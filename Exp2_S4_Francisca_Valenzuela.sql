--================================================================================
--CASO 1: PROGRAMA DE PUNTOS CÍRCULO ALL THE BEST
--================================================================================

-- Configuración para mostrar salida del bloque
SET SERVEROUTPUT ON;

-- Declaración de variables BIND para parámetros de entrada
-- Estas variables permiten ingresar los tramos de montos de forma paramétrica
VAR b_tramo1_min NUMBER;
VAR b_tramo1_max NUMBER;
VAR b_tramo2_min NUMBER;
VAR b_tramo2_max NUMBER;
VAR b_tramo3_min NUMBER;

-- Asignación de valores a los tramos de montos anuales
EXEC :b_tramo1_min := 500000;
EXEC :b_tramo1_max := 700000;
EXEC :b_tramo2_min := 700001;
EXEC :b_tramo2_max := 900000;
EXEC :b_tramo3_min := 900001;

DECLARE
    -- ========================================================================
    -- SECCIÓN: DEFINICIÓN DE TIPOS COMPUESTOS
    -- ========================================================================
    
    -- VARRAY para almacenar los valores de puntos (normales y extras)
    -- Índice 1: Puntos normales (250)
    -- Índice 2: Puntos extras tramo 1 (300)
    -- Índice 3: Puntos extras tramo 2 (550)
    -- Índice 4: Puntos extras tramo 3 (700)
    TYPE tipo_puntos IS VARRAY(4) OF NUMBER(5);
    v_array_puntos tipo_puntos := tipo_puntos(250, 300, 550, 700);
    
    -- Registro PL/SQL para almacenar información del cliente y sus transacciones
    TYPE reg_cliente_transac IS RECORD (
        numrun          CLIENTE.numrun%TYPE,
        dv              CLIENTE.dvrun%TYPE,
        tipo_cliente    CLIENTE.cod_tipo_cliente%TYPE,
        monto_anual     NUMBER(12,2) := 0
    );
    
    v_reg_cliente reg_cliente_transac;
    
    -- ========================================================================
    -- SECCIÓN: DECLARACIÓN DE CURSORES
    -- ========================================================================
    
    -- Variable de cursor para obtener resumen mensual de transacciones
    -- Este cursor obtiene información agrupada por mes y tipo de transacción
    TYPE tipo_cursor_resumen IS REF CURSOR;
    cur_resumen tipo_cursor_resumen;
    
    -- Variables para almacenar datos del cursor de resumen
    v_mes_anno              VARCHAR2(6);
    v_monto_total_compras   NUMBER(12,2);
    v_total_puntos_compras  NUMBER(12,2);
    v_monto_total_avances   NUMBER(12,2);
    v_total_puntos_avances  NUMBER(12,2);
    v_monto_total_savances  NUMBER(12,2);
    v_total_puntos_savances NUMBER(12,2);
    
    -- Cursor explícito con parámetro para obtener detalle de transacciones
    -- Parámetro p_anno_proceso: año de las transacciones a procesar
    CURSOR cur_detalle(p_anno_proceso NUMBER) IS
        SELECT c.numrun,
               c.dvrun,
               tc.nro_tarjeta,
               t.nro_transaccion,
               t.fecha_transaccion,
               tt.nombre_tptran_tarjeta,
               t.monto_total_transaccion,
               c.cod_tipo_cliente,
               EXTRACT(MONTH FROM t.fecha_transaccion) AS mes_transac,
               EXTRACT(YEAR FROM t.fecha_transaccion) AS anno_transac
        FROM TRANSACCION_TARJETA_CLIENTE t
        INNER JOIN TARJETA_CLIENTE tc ON t.nro_tarjeta = tc.nro_tarjeta
        INNER JOIN CLIENTE c ON tc.numrun = c.numrun
        INNER JOIN TIPO_TRANSACCION_TARJETA tt ON t.cod_tptran_tarjeta = tt.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM t.fecha_transaccion) = p_anno_proceso
        ORDER BY t.fecha_transaccion, c.numrun, t.nro_transaccion;
    
    v_detalle cur_detalle%ROWTYPE;
    
    -- ========================================================================
    -- SECCIÓN: VARIABLES DE CONTROL Y CÁLCULO
    -- ========================================================================
    
    v_anno_proceso      NUMBER(4);     -- Año de las transacciones a procesar
    v_puntos_calculados NUMBER(10,2);  -- Puntos calculados para cada transacción
    v_puntos_normales   NUMBER(10,2);  -- Puntos normales (250 por cada $100.000)
    v_puntos_extras     NUMBER(10,2);  -- Puntos extras según tramo
    v_monto_cien_mil    NUMBER(10,2);  -- Cantidad de veces $100.000 en el monto
    v_total_registros   NUMBER(8) := 0; -- Contador de registros procesados
    
BEGIN
    -- ========================================================================
    -- SECCIÓN: INICIALIZACIÓN Y PREPARACIÓN
    -- ========================================================================
    
    DBMS_OUTPUT.PUT_LINE('========================================');
    DBMS_OUTPUT.PUT_LINE('PROCESAMIENTO DE PUNTOS TARJETA CATB');
    DBMS_OUTPUT.PUT_LINE('========================================');
    DBMS_OUTPUT.PUT_LINE('');
    
    -- Calcular el año anterior al año actual de ejecución
    -- Si se ejecuta en 2026, procesará transacciones de 2025
    v_anno_proceso := EXTRACT(YEAR FROM SYSDATE) - 1;
    
    DBMS_OUTPUT.PUT_LINE('Año de proceso: ' || v_anno_proceso);
    DBMS_OUTPUT.PUT_LINE('Fecha de ejecución: ' || TO_CHAR(SYSDATE, 'DD/MM/YYYY HH24:MI:SS'));
    DBMS_OUTPUT.PUT_LINE('');
    
    -- Truncar tablas para permitir múltiples ejecuciones del bloque
    -- EXECUTE IMMEDIATE permite ejecutar DDL en tiempo de ejecución
    DBMS_OUTPUT.PUT_LINE('Limpiando tablas de resultados...');
    EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_PUNTOS_TARJETA_CATB';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_PUNTOS_TARJETA_CATB';
    DBMS_OUTPUT.PUT_LINE('Tablas truncadas exitosamente.');
    DBMS_OUTPUT.PUT_LINE('');
    
    -- ========================================================================
    -- SECCIÓN: PROCESAMIENTO DE DETALLE DE TRANSACCIONES
    -- ========================================================================
    
    DBMS_OUTPUT.PUT_LINE('Iniciando procesamiento de transacciones...');
    
    -- Abrir cursor explícito con parámetro
    OPEN cur_detalle(v_anno_proceso);
    
    -- Procesar cada transacción del año anterior
    LOOP
        -- Obtener siguiente registro del cursor
        FETCH cur_detalle INTO v_detalle;
        
        -- Salir del loop cuando no hay más registros
        EXIT WHEN cur_detalle%NOTFOUND;
        
        -- Inicializar variables para cada transacción
        v_puntos_normales := 0;
        v_puntos_extras := 0;
        v_puntos_calculados := 0;
        
        -- ====================================================================
        -- CÁLCULO DE PUNTOS NORMALES
        -- ====================================================================
        -- Calcular cuántas veces cabe $100.000 en el monto de la transacción
        -- TRUNC se usa para obtener solo la parte entera
        v_monto_cien_mil := TRUNC(v_detalle.monto_total_transaccion / 100000);
        
        -- Calcular puntos normales: 250 puntos por cada $100.000
        -- Se usa el primer elemento del VARRAY (índice 1)
        IF v_monto_cien_mil > 0 THEN
            v_puntos_normales := v_monto_cien_mil * v_array_puntos(1);
        END IF;
        
        -- ====================================================================
        -- CÁLCULO DE PUNTOS EXTRAS (solo para Dueñas de Casa y Pensionados)
        -- ====================================================================
        -- Código tipo cliente 30: Dueña de Casa
        -- Código tipo cliente 40: Pensionado/Tercera Edad
        IF v_detalle.cod_tipo_cliente IN (30, 40) THEN
            
            -- Obtener monto anual acumulado del cliente
            -- Se requiere para determinar el tramo de puntos extras
            SELECT NVL(SUM(t.monto_total_transaccion), 0)
            INTO v_reg_cliente.monto_anual
            FROM TRANSACCION_TARJETA_CLIENTE t
            INNER JOIN TARJETA_CLIENTE tc ON t.nro_tarjeta = tc.nro_tarjeta
            WHERE tc.numrun = v_detalle.numrun
            AND EXTRACT(YEAR FROM t.fecha_transaccion) = v_anno_proceso;
            
            -- Estructura condicional para determinar tramo de puntos extras
            -- Tramo 1: $500.000 - $700.000 -> 300 puntos extras
            IF v_reg_cliente.monto_anual >= :b_tramo1_min AND 
               v_reg_cliente.monto_anual <= :b_tramo1_max THEN
                v_puntos_extras := v_monto_cien_mil * v_array_puntos(2);
                
            -- Tramo 2: $700.001 - $900.000 -> 550 puntos extras
            ELSIF v_reg_cliente.monto_anual >= :b_tramo2_min AND 
                  v_reg_cliente.monto_anual <= :b_tramo2_max THEN
                v_puntos_extras := v_monto_cien_mil * v_array_puntos(3);
                
            -- Tramo 3: Más de $900.000 -> 700 puntos extras
            ELSIF v_reg_cliente.monto_anual > :b_tramo3_min THEN
                v_puntos_extras := v_monto_cien_mil * v_array_puntos(4);
            END IF;
            
        END IF;
        
        -- Calcular puntos totales (normales + extras)
        v_puntos_calculados := v_puntos_normales + v_puntos_extras;
        
        -- ====================================================================
        -- INSERCIÓN EN TABLA DE DETALLE
        -- ====================================================================
        INSERT INTO DETALLE_PUNTOS_TARJETA_CATB (
            numrun,
            dvrun,
            nro_tarjeta,
            nro_transaccion,
            fecha_transaccion,
            tipo_transaccion,
            monto_transaccion,
            puntos_allthebest
        ) VALUES (
            v_detalle.numrun,
            v_detalle.dvrun,
            v_detalle.nro_tarjeta,
            v_detalle.nro_transaccion,
            v_detalle.fecha_transaccion,
            v_detalle.nombre_tptran_tarjeta,
            v_detalle.monto_total_transaccion,
            v_puntos_calculados
        );
        
        -- Incrementar contador de registros procesados
        v_total_registros := v_total_registros + 1;
        
    END LOOP;
    
    -- Cerrar cursor explícito
    CLOSE cur_detalle;
    
    DBMS_OUTPUT.PUT_LINE('Registros procesados en detalle: ' || v_total_registros);
    DBMS_OUTPUT.PUT_LINE('');
    
    -- ========================================================================
    -- SECCIÓN: PROCESAMIENTO DE RESUMEN MENSUAL
    -- ========================================================================
    
    DBMS_OUTPUT.PUT_LINE('Generando resumen mensual...');
    
    -- Abrir variable de cursor con consulta de resumen
    -- Agrupa transacciones por mes y tipo, calculando totales
    OPEN cur_resumen FOR
        SELECT LPAD(EXTRACT(MONTH FROM t.fecha_transaccion), 2, '0') || 
               EXTRACT(YEAR FROM t.fecha_transaccion) AS mes_anno,
               -- Montos y puntos para COMPRAS
               NVL(SUM(CASE WHEN tt.cod_tptran_tarjeta = 101 
                            THEN t.monto_total_transaccion 
                            ELSE 0 END), 0) AS monto_total_compras,
               NVL(SUM(CASE WHEN tt.cod_tptran_tarjeta = 101 
                            THEN d.puntos_allthebest 
                            ELSE 0 END), 0) AS total_puntos_compras,
               -- Montos y puntos para AVANCES
               NVL(SUM(CASE WHEN tt.cod_tptran_tarjeta = 102 
                            THEN t.monto_total_transaccion 
                            ELSE 0 END), 0) AS monto_total_avances,
               NVL(SUM(CASE WHEN tt.cod_tptran_tarjeta = 102 
                            THEN d.puntos_allthebest
                            ELSE 0 END), 0) AS total_puntos_avances,
               -- Montos y puntos para SÚPER AVANCES
               NVL(SUM(CASE WHEN tt.cod_tptran_tarjeta = 103 
                            THEN t.monto_total_transaccion 
                            ELSE 0 END), 0) AS monto_total_savances,
               NVL(SUM(CASE WHEN tt.cod_tptran_tarjeta = 103 
                            THEN d.puntos_allthebest 
                            ELSE 0 END), 0) AS total_puntos_savances
        FROM TRANSACCION_TARJETA_CLIENTE t
        INNER JOIN TIPO_TRANSACCION_TARJETA tt ON t.cod_tptran_tarjeta = tt.cod_tptran_tarjeta
        INNER JOIN DETALLE_PUNTOS_TARJETA_CATB d ON t.nro_tarjeta = d.nro_tarjeta 
                                                 AND t.nro_transaccion = d.nro_transaccion
        WHERE EXTRACT(YEAR FROM t.fecha_transaccion) = v_anno_proceso
        GROUP BY EXTRACT(MONTH FROM t.fecha_transaccion), 
                 EXTRACT(YEAR FROM t.fecha_transaccion)
        ORDER BY EXTRACT(MONTH FROM t.fecha_transaccion);
    
    -- Procesar resultados del cursor de resumen
    v_total_registros := 0;
    
    LOOP
        -- Obtener siguiente registro del cursor de resumen
        FETCH cur_resumen INTO v_mes_anno,
                               v_monto_total_compras,
                               v_total_puntos_compras,
                               v_monto_total_avances,
                               v_total_puntos_avances,
                               v_monto_total_savances,
                               v_total_puntos_savances;
        
        -- Salir del loop cuando no hay más registros
        EXIT WHEN cur_resumen%NOTFOUND;
        
        -- Insertar resumen mensual en tabla correspondiente
        INSERT INTO RESUMEN_PUNTOS_TARJETA_CATB (
            mes_anno,
            monto_total_compras,
            total_puntos_compras,
            monto_total_avances,
            total_puntos_avances,
            monto_total_savances,
            total_puntos_savances
        ) VALUES (
            v_mes_anno,
            v_monto_total_compras,
            v_total_puntos_compras,
            v_monto_total_avances,
            v_total_puntos_avances,
            v_monto_total_savances,
            v_total_puntos_savances
        );
        
        v_total_registros := v_total_registros + 1;
        
    END LOOP;
    
    -- Cerrar variable de cursor
    CLOSE cur_resumen;
    
    DBMS_OUTPUT.PUT_LINE('Registros generados en resumen: ' || v_total_registros);
    DBMS_OUTPUT.PUT_LINE('');
    
    -- ========================================================================
    -- SECCIÓN: CONFIRMACIÓN DE TRANSACCIÓN
    -- ========================================================================
    
    -- Confirmar todos los cambios realizados
    COMMIT;
    
    DBMS_OUTPUT.PUT_LINE('========================================');
    DBMS_OUTPUT.PUT_LINE('PROCESAMIENTO COMPLETADO EXITOSAMENTE');
    DBMS_OUTPUT.PUT_LINE('========================================');
    
EXCEPTION
    -- ========================================================================
    -- SECCIÓN: MANEJO DE EXCEPCIONES
    -- ========================================================================
    
    WHEN OTHERS THEN
        -- Deshacer cambios en caso de error
        ROLLBACK;
        
        -- Mostrar información del error
        DBMS_OUTPUT.PUT_LINE('');
        DBMS_OUTPUT.PUT_LINE('========================================');
        DBMS_OUTPUT.PUT_LINE('ERROR EN EL PROCESAMIENTO');
        DBMS_OUTPUT.PUT_LINE('========================================');
        DBMS_OUTPUT.PUT_LINE('Código de error: ' || SQLCODE);
        DBMS_OUTPUT.PUT_LINE('Mensaje de error: ' || SQLERRM);
        DBMS_OUTPUT.PUT_LINE('Se ha realizado ROLLBACK de todos los cambios.');
        
END;
/

-- ========================================================================
-- CONSULTAS DE VERIFICACIÓN
-- ========================================================================

-- Mostrar algunos registros de la tabla de detalle
SELECT * FROM DETALLE_PUNTOS_TARJETA_CATB
WHERE ROWNUM <= 20
ORDER BY fecha_transaccion, numrun;

-- Mostrar resumen mensual completo
SELECT * FROM RESUMEN_PUNTOS_TARJETA_CATB
ORDER BY mes_anno;



--================================================================================
--CASO 2: LEY DE OPERACIONES DE AVANCES Y SÚPER AVANCES
--================================================================================

-- Configuración para mostrar salida del bloque
SET SERVEROUTPUT ON;

DECLARE
    -- ========================================================================
    -- SECCIÓN: DECLARACIÓN DE CURSORES EXPLÍCITOS
    -- ========================================================================
    
    -- Cursor explícito para obtener resumen mensual de aportes
    -- Agrupa por mes, año y tipo de transacción (Avance o Súper Avance)
    CURSOR cur_resumen IS
        SELECT LPAD(EXTRACT(MONTH FROM t.fecha_transaccion), 2, '0') || 
               EXTRACT(YEAR FROM t.fecha_transaccion) AS mes_anno,
               tt.nombre_tptran_tarjeta AS tipo_transaccion,
               EXTRACT(MONTH FROM t.fecha_transaccion) AS mes_num,
               EXTRACT(YEAR FROM t.fecha_transaccion) AS anno_num,
               tt.cod_tptran_tarjeta
        FROM TRANSACCION_TARJETA_CLIENTE t
        INNER JOIN TIPO_TRANSACCION_TARJETA tt ON t.cod_tptran_tarjeta = tt.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM t.fecha_transaccion) = EXTRACT(YEAR FROM SYSDATE) 
        AND tt.cod_tptran_tarjeta IN (102, 103) -- Solo Avances y Súper Avances
        GROUP BY EXTRACT(MONTH FROM t.fecha_transaccion),
                 EXTRACT(YEAR FROM t.fecha_transaccion),
                 tt.nombre_tptran_tarjeta,
                 tt.cod_tptran_tarjeta
        ORDER BY EXTRACT(MONTH FROM t.fecha_transaccion),
                 tt.cod_tptran_tarjeta;
    
    v_resumen cur_resumen%ROWTYPE;
    
    -- Cursor explícito con parámetro para obtener detalle de transacciones
    -- Parámetros: p_mes (mes a procesar), p_anno (año a procesar), p_cod_tipo (tipo transacción)
    CURSOR cur_detalle(p_mes NUMBER, p_anno NUMBER, p_cod_tipo NUMBER) IS
        SELECT c.numrun,
               c.dvrun,
               tc.nro_tarjeta,
               t.nro_transaccion,
               t.fecha_transaccion,
               tt.nombre_tptran_tarjeta,
               t.monto_transaccion,      
               tt.tasaint_tptran_tarjeta
        FROM TRANSACCION_TARJETA_CLIENTE t
        INNER JOIN TARJETA_CLIENTE tc ON t.nro_tarjeta = tc.nro_tarjeta
        INNER JOIN CLIENTE c ON tc.numrun = c.numrun
        INNER JOIN TIPO_TRANSACCION_TARJETA tt ON t.cod_tptran_tarjeta = tt.cod_tptran_tarjeta
        WHERE EXTRACT(MONTH FROM t.fecha_transaccion) = p_mes
        AND EXTRACT(YEAR FROM t.fecha_transaccion) = p_anno
        AND tt.cod_tptran_tarjeta = p_cod_tipo
        ORDER BY t.fecha_transaccion, c.numrun;
    
    v_detalle cur_detalle%ROWTYPE;
    
    -- ========================================================================
    -- SECCIÓN: VARIABLES DE CONTROL Y CÁLCULO
    -- ========================================================================
    
    v_anno_proceso      NUMBER(4);      -- Año anterior de procesamiento
    v_aporte_sbif       NUMBER(12,2);   -- Aporte calculado para SBIF
    v_porcentaje_aporte NUMBER(5,2);    -- Porcentaje de aporte según tramo
    v_monto_total       NUMBER(12,2);   -- Monto total con intereses
    v_total_monto_mes   NUMBER(12,2);   -- Total de montos por mes y tipo
    v_total_aporte_mes  NUMBER(12,2);   -- Total de aportes por mes y tipo
    v_total_registros   NUMBER(8) := 0; -- Contador de registros procesados
    v_total_detalle     NUMBER(8) := 0; -- Contador de detalles procesados
    
    -- Variables para manejo de tramos de aporte
    v_tramo_inf         NUMBER(12,2);
    v_tramo_sup         NUMBER(12,2);
    
BEGIN
    -- ========================================================================
    -- SECCIÓN: INICIALIZACIÓN Y PREPARACIÓN
    -- ========================================================================
    
    DBMS_OUTPUT.PUT_LINE('========================================');
    DBMS_OUTPUT.PUT_LINE('PROCESAMIENTO DE APORTES SBIF');
    DBMS_OUTPUT.PUT_LINE('Ley de Operaciones de Avances y Súper Avances');
    DBMS_OUTPUT.PUT_LINE('========================================');
    DBMS_OUTPUT.PUT_LINE('');
    
    -- Obtener año  para procesamiento
    v_anno_proceso := EXTRACT(YEAR FROM SYSDATE);
    
    DBMS_OUTPUT.PUT_LINE('Año de proceso: ' || v_anno_proceso);
    DBMS_OUTPUT.PUT_LINE('Fecha de ejecución: ' || TO_CHAR(SYSDATE, 'DD/MM/YYYY HH24:MI:SS'));
    DBMS_OUTPUT.PUT_LINE('');
    
    -- Truncar tablas para permitir múltiples ejecuciones del bloque
    DBMS_OUTPUT.PUT_LINE('Limpiando tablas de resultados...');
    EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_APORTE_SBIF';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_APORTE_SBIF';
    DBMS_OUTPUT.PUT_LINE('Tablas truncadas exitosamente.');
    DBMS_OUTPUT.PUT_LINE('');
    
    -- ========================================================================
    -- SECCIÓN: PROCESAMIENTO DE RESUMEN Y DETALLE
    -- ========================================================================
    
    DBMS_OUTPUT.PUT_LINE('Iniciando procesamiento de transacciones...');
    
    -- Abrir cursor de resumen
    OPEN cur_resumen;
    
    -- Procesar cada mes y tipo de transacción
    LOOP
        -- Obtener siguiente registro del cursor de resumen
        FETCH cur_resumen INTO v_resumen;
        
        -- Salir del loop cuando no hay más registros
        EXIT WHEN cur_resumen%NOTFOUND;
        
        -- Inicializar acumuladores para este mes y tipo
        v_total_monto_mes := 0;
        v_total_aporte_mes := 0;
        
        -- ====================================================================
        -- PROCESAMIENTO DE DETALLE PARA CADA MES/TIPO
        -- ====================================================================
        
        -- Abrir cursor de detalle con parámetros del resumen actual
        OPEN cur_detalle(v_resumen.mes_num, v_resumen.anno_num, v_resumen.cod_tptran_tarjeta);
        
        LOOP
            -- Obtener siguiente transacción del mes/tipo actual
            FETCH cur_detalle INTO v_detalle;
            
            -- Salir cuando no hay más transacciones
            EXIT WHEN cur_detalle%NOTFOUND;
            
            -- Inicializar variables de cálculo
            v_aporte_sbif := 0;
            v_porcentaje_aporte := 0;
            v_monto_total := 0;
            
            -- ================================================================
            -- CÁLCULO DEL MONTO TOTAL CON INTERESES
            -- ================================================================
            -- El aporte se basa en el monto TOTAL de la transacción
            -- (monto + tasa de interés aplicada)
            v_monto_total := v_detalle.monto_transaccion * (1 + v_detalle.tasaint_tptran_tarjeta / 100);
            
            -- ================================================================
            -- CÁLCULO DEL APORTE SEGÚN TRAMOS DE LA TABLA TRAMO_APORTE_SBIF
            -- ================================================================
            
            -- Obtener el tramo correspondiente usando un cursor implícito
            BEGIN
                SELECT porc_aporte_sbif,
                       tramo_inf_av_sav,
                       tramo_sup_av_sav
                INTO v_porcentaje_aporte,
                     v_tramo_inf,
                     v_tramo_sup
                FROM TRAMO_APORTE_SBIF
                WHERE v_monto_total >= tramo_inf_av_sav
                AND v_monto_total <= tramo_sup_av_sav
                AND ROWNUM = 1;
                
                -- Calcular el aporte aplicando el porcentaje al monto total
                v_aporte_sbif := v_monto_total * (v_porcentaje_aporte / 100);
                
            EXCEPTION
                WHEN NO_DATA_FOUND THEN
                    -- Si no se encuentra tramo, el aporte es 0
                    v_aporte_sbif := 0;
                    v_porcentaje_aporte := 0;
                    DBMS_OUTPUT.PUT_LINE('ADVERTENCIA: Monto ' || v_monto_total || 
                                       ' no está en ningún tramo de TRAMO_APORTE_SBIF');
            END;
            
            -- ================================================================
            -- INSERCIÓN EN TABLA DE DETALLE
            -- ================================================================
            INSERT INTO DETALLE_APORTE_SBIF (
                numrun,
                dvrun,
                nro_tarjeta,
                nro_transaccion,
                fecha_transaccion,
                tipo_transaccion,
                monto_transaccion,
                aporte_sbif
            ) VALUES (
                v_detalle.numrun,
                v_detalle.dvrun,
                v_detalle.nro_tarjeta,
                v_detalle.nro_transaccion,
                v_detalle.fecha_transaccion,
                v_detalle.nombre_tptran_tarjeta,
                ROUND(v_monto_total, 0),      -- Redondear a entero
                ROUND(v_aporte_sbif, 0)       -- Redondear a entero
            );
            
            -- Acumular para el total del mes/tipo
            v_total_monto_mes := v_total_monto_mes + v_monto_total;
            v_total_aporte_mes := v_total_aporte_mes + v_aporte_sbif;
            
            -- Incrementar contador de detalles procesados
            v_total_detalle := v_total_detalle + 1;
            
        END LOOP;
        
        -- Cerrar cursor de detalle
        CLOSE cur_detalle;
        
        -- ====================================================================
        -- INSERCIÓN EN TABLA DE RESUMEN
        -- ====================================================================
        -- NOTA: Se verificó que la columna se llama APORTE_TOTAL_ABIF en el script
        INSERT INTO RESUMEN_APORTE_SBIF (
            mes_anno,
            tipo_transaccion,
            monto_total_transacciones,
            aporte_total_abif
        ) VALUES (
            v_resumen.mes_anno,
            v_resumen.tipo_transaccion,
            ROUND(v_total_monto_mes, 0),     -- Redondear a entero
            ROUND(v_total_aporte_mes, 0)     -- Redondear a entero
        );
        
        -- Incrementar contador de resúmenes procesados
        v_total_registros := v_total_registros + 1;
        
    END LOOP;
    
    -- Cerrar cursor de resumen
    CLOSE cur_resumen;
    
    DBMS_OUTPUT.PUT_LINE('Registros procesados en detalle: ' || v_total_detalle);
    DBMS_OUTPUT.PUT_LINE('Registros generados en resumen: ' || v_total_registros);
    DBMS_OUTPUT.PUT_LINE('');
    
    -- ========================================================================
    -- SECCIÓN: CONFIRMACIÓN DE TRANSACCIÓN
    -- ========================================================================
    
    -- Confirmar todos los cambios realizados
    COMMIT;
    
    DBMS_OUTPUT.PUT_LINE('========================================');
    DBMS_OUTPUT.PUT_LINE('PROCESAMIENTO COMPLETADO EXITOSAMENTE');
    DBMS_OUTPUT.PUT_LINE('========================================');
    
EXCEPTION
    -- ========================================================================
    -- SECCIÓN: MANEJO DE EXCEPCIONES
    -- ========================================================================
    
    WHEN OTHERS THEN
        -- Deshacer cambios en caso de error
        ROLLBACK;
        
        -- Cerrar cursores si están abiertos
        IF cur_resumen%ISOPEN THEN
            CLOSE cur_resumen;
        END IF;
        
        IF cur_detalle%ISOPEN THEN
            CLOSE cur_detalle;
        END IF;
        
        -- Mostrar información del error
        DBMS_OUTPUT.PUT_LINE('');
        DBMS_OUTPUT.PUT_LINE('========================================');
        DBMS_OUTPUT.PUT_LINE('ERROR EN EL PROCESAMIENTO');
        DBMS_OUTPUT.PUT_LINE('========================================');
        DBMS_OUTPUT.PUT_LINE('Código de error: ' || SQLCODE);
        DBMS_OUTPUT.PUT_LINE('Mensaje de error: ' || SQLERRM);
        DBMS_OUTPUT.PUT_LINE('Se ha realizado ROLLBACK de todos los cambios.');
        
END;
/

-- ========================================================================
-- CONSULTAS DE VERIFICACIÓN 
-- ========================================================================

-- Verificación del DETALLE (Por Fecha y RUN)
SELECT * FROM DETALLE_APORTE_SBIF
ORDER BY fecha_transaccion, numrun;

-- Verificación del RESUMEN (Por Mes, Año y Tipo)
SELECT * FROM RESUMEN_APORTE_SBIF
ORDER BY SUBSTR(mes_anno, 3, 4), SUBSTR(mes_anno, 1, 2), tipo_transaccion;
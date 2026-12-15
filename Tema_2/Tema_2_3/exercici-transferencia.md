# Exercici 1: Transferència bancària

## Objectiu

Escriure amb T-SQL una **transacció completa**: validacions, canvis en diverses taules, gestió d'errors i tria raonada del nivell d'aïllament. Encara **no** farem cap procediment emmagatzemat (stored procedure): escriurem un *script* que s'executa directament.

| Fase | Temps orientatiu |
|------|------------------|
| Explicació del context i creació de les taules | 15 min |
| Parts 1 i 2: validacions i accions | 40 min |
| Part 3: transacció | 15 min |
| Part 4: nivell d'aïllament | 25 min |
| Correcció | 20 min |

---

## Context

Un banc permet fer transferències entre comptes. Cada cop que es fa una transferència:

- Es **resta** l'import del saldo del compte d'origen.
- Es **suma** l'import al saldo del compte de destí.
- S'anota un **moviment** a cada compte. El moviment guarda també el **saldo resultant**, és a dir, el saldo que ha quedat al compte just després de l'operació (com a l'extracte del banc).

A més, per seguretat, cada client té un **límit diari**: la suma de tots els diners que ordena transferir en un dia, **des de qualsevol compte**, no pot superar aquest límit.

## Taules

Executa aquest script per preparar la base de dades. El pots tornar a executar sempre que vulguis començar de nou.

```sql
-- Només el primer cop:
CREATE DATABASE banc;
```

```sql
USE banc;

DROP TABLE IF EXISTS moviments;
DROP TABLE IF EXISTS comptes;
DROP TABLE IF EXISTS clients;

CREATE TABLE clients (
    id INT NOT NULL PRIMARY KEY,
    nom VARCHAR(100) NOT NULL,
    limit_diari DECIMAL(10, 2) NOT NULL
);

CREATE TABLE comptes (
    id INT NOT NULL PRIMARY KEY,
    descripcio VARCHAR(100) NOT NULL,
    saldo DECIMAL(10, 2) NOT NULL
);

CREATE TABLE moviments (
    id INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    moment DATETIME NOT NULL DEFAULT GETDATE(),
    id_compte INT NOT NULL REFERENCES comptes(id),
    id_client INT NOT NULL REFERENCES clients(id), -- qui ordena l'operació
    import DECIMAL(10, 2) NOT NULL,                -- negatiu: surten diners; positiu: n'entren
    saldo_resultant DECIMAL(10, 2) NOT NULL
);

INSERT INTO clients (id, nom, limit_diari) VALUES
(1, 'Anna', 1000),
(2, 'Biel', 500);

INSERT INTO comptes (id, descripcio, saldo) VALUES
(1, 'Compte corrent', 2000),
(2, 'Compte d''estalvi', 1500),
(3, 'Compte del lloguer', 300),
(4, 'Compte de la llum', 0);

-- Ingressos inicials, fets fa una setmana
INSERT INTO moviments (moment, id_compte, id_client, import, saldo_resultant) VALUES
(DATEADD(DAY, -7, GETDATE()), 1, 1, 2000, 2000),
(DATEADD(DAY, -7, GETDATE()), 2, 1, 1500, 1500),
(DATEADD(DAY, -7, GETDATE()), 3, 2, 300, 300);
```

Per simplificar, no comprovarem si el client està autoritzat a operar amb el compte d'origen.

## Consulta de comprovació

Si tot és correcte, el saldo de cada compte coincideix **sempre** amb la suma dels seus moviments. Executa aquesta consulta després de cada prova:

```sql
SELECT c.id, c.descripcio, c.saldo,
       COALESCE(SUM(m.import), 0) AS suma_moviments,
       CASE WHEN c.saldo = COALESCE(SUM(m.import), 0)
            THEN 'OK' ELSE 'INCOHERENT' END AS estat
FROM comptes c
LEFT JOIN moviments m ON m.id_compte = c.id
GROUP BY c.id, c.descripcio, c.saldo;
```

---

## Part 1: variables i validacions

Parteix d'aquest esquelet. Les variables de l'inici són les dades de la transferència.

```sql
DECLARE @id_client INT = 1;
DECLARE @origen INT = 1;
DECLARE @desti INT = 3;
DECLARE @import DECIMAL(10, 2) = 100;

BEGIN TRY

    -- Validacions
    -- ...

    -- Accions
    -- ...

    PRINT 'Transferència feta';
END TRY
BEGIN CATCH
    THROW; -- torna a llançar l'error perquè el puguem veure
END CATCH;
```

Escriu les validacions. Si alguna no es compleix, llança un error amb `RAISERROR('missatge', 16, 1);`.

1. L'import és més gran que 0.
2. El compte d'origen i el de destí són diferents.
3. El client existeix.
4. El compte d'origen existeix.
5. El compte de destí existeix.
6. El compte d'origen té prou saldo.
7. El client no supera el límit diari: el que ja ha transferit avui, més l'import actual, no supera `limit_diari`.

> **Per què cal el `TRY`?** Dins d'un bloc `TRY`, un `RAISERROR` de severitat 16 fa saltar l'execució al `CATCH`. Fora del `TRY`, mostraria el missatge però **continuaria executant** les instruccions següents!

<details>
<summary>Pistes</summary>

- Si fas `SELECT @saldo = saldo FROM comptes WHERE id = @origen` i el compte no existeix, la variable es queda a `NULL`.
- Els moviments d'avui són els que compleixen `moment >= CAST(GETDATE() AS DATE)`.
- Els diners que surten tenen l'import negatiu.
- Si avui no hi ha cap moviment, `SUM` retorna `NULL`. Fes servir `COALESCE`.

</details>

## Part 2: accions

Escriu les quatre instruccions que fan la transferència, en aquest ordre:

1. Restar l'import al compte d'origen.
2. Anotar el moviment del compte d'origen, amb el saldo resultant.
3. Sumar l'import al compte de destí.
4. Anotar el moviment del compte de destí, amb el saldo resultant.

Comprova que una transferència de 100 € del compte 1 al 3 funciona i que la consulta de comprovació dona `OK` a tots els comptes.

Prova també que cada validació atura la transferència:

| Client | Origen | Destí | Import | Resultat esperat |
|--------|--------|-------|--------|------------------|
| 1 | 1 | 3 | -50 | Error: import incorrecte |
| 1 | 1 | 1 | 50 | Error: comptes iguals |
| 9 | 1 | 3 | 50 | Error: el client no existeix |
| 1 | 9 | 3 | 50 | Error: el compte d'origen no existeix |
| 1 | 1 | 9 | 50 | Error: el compte de destí no existeix |
| 2 | 3 | 1 | 450 | Error: saldo insuficient |
| 1 | 1 | 3 | 1001 | Error: límit diari superat |

## Part 3: i si falla a mig camí?

1. Torna a executar l'script de creació de les taules.
2. Afegeix aquesta línia **entre l'acció 2 i l'acció 3** per simular una fallada:

   ```sql
   RAISERROR('Fallada simulada', 16, 1);
   ```

3. Executa la transferència i mira els saldos. On són els diners? Per què la consulta de comprovació diu `OK` si falten diners?
4. Torna a crear les taules i converteix l'script en una **transacció** amb `BEGIN TRANSACTION`, `COMMIT` i `ROLLBACK`. On ha d'anar cada instrucció?
5. Repeteix la prova amb la fallada simulada. Ara els saldos no han de canviar.
6. Treu la fallada simulada.

## Part 4: nivell d'aïllament

L'Anna té un límit diari de 1000 €. Què passa si ordena **dues transferències de 600 € alhora**, des de comptes diferents?

1. Torna a crear les taules.
2. Afegeix `WAITFOR DELAY '00:00:10';` entre les validacions i les accions. Així tindràs temps d'executar les dues transaccions en paral·lel.
3. Obre dues finestres (dues connexions) i executa-hi l'script amb menys de 10 segons de diferència:

   | Finestra | Client | Origen | Destí | Import |
   |----------|--------|--------|-------|--------|
   | 1 | 1 | 1 | 3 | 600 |
   | 2 | 1 | 2 | 4 | 600 |

4. Repeteix la prova amb cada nivell d'aïllament i omple la taula. Torna a crear les taules abans de cada prova.

   | Nivell | S'han fet les dues transferències? | S'ha respectat el límit? |
   |--------|------------------------------------|--------------------------|
   | `READ COMMITTED` | | |
   | `REPEATABLE READ` | | |
   | `SERIALIZABLE` | | |

5. Quin nivell d'aïllament triaries? Quina anomalia evita?

> **Compte!** Escriu `SET TRANSACTION ISOLATION LEVEL` abans de `BEGIN TRANSACTION`, perquè el nivell s'apliqui a tota la transacció. El nivell es manté a la connexió fins que el canviïs.

Quan acabis, treu el `WAITFOR`.

---

## Solució

<details>
<summary>Script complet</summary>

```sql
DECLARE @id_client INT = 1;
DECLARE @origen INT = 1;
DECLARE @desti INT = 3;
DECLARE @import DECIMAL(10, 2) = 100;

SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

BEGIN TRY
    BEGIN TRANSACTION;

    -- Validacions

    IF @import <= 0
        RAISERROR('L''import ha de ser més gran que 0', 16, 1);

    IF @origen = @desti
        RAISERROR('Els comptes han de ser diferents', 16, 1);

    DECLARE @limit_diari DECIMAL(10, 2);
    SELECT @limit_diari = limit_diari FROM clients WHERE id = @id_client;

    IF @limit_diari IS NULL
        RAISERROR('El client no existeix', 16, 1);

    DECLARE @saldo_origen DECIMAL(10, 2);
    SELECT @saldo_origen = saldo FROM comptes WHERE id = @origen;

    IF @saldo_origen IS NULL
        RAISERROR('El compte d''origen no existeix', 16, 1);

    IF NOT EXISTS (SELECT 1 FROM comptes WHERE id = @desti)
        RAISERROR('El compte de destí no existeix', 16, 1);

    IF @saldo_origen < @import
        RAISERROR('El saldo és insuficient', 16, 1);

    DECLARE @transferit_avui DECIMAL(10, 2);
    SELECT @transferit_avui = COALESCE(SUM(-import), 0)
    FROM moviments
    WHERE id_client = @id_client
      AND import < 0
      AND moment >= CAST(GETDATE() AS DATE);

    IF @transferit_avui + @import > @limit_diari
        RAISERROR('Se supera el límit diari del client', 16, 1);

    -- Accions

    UPDATE comptes SET saldo = saldo - @import WHERE id = @origen;

    INSERT INTO moviments (id_compte, id_client, import, saldo_resultant)
    SELECT id, @id_client, -@import, saldo
    FROM comptes
    WHERE id = @origen;

    UPDATE comptes SET saldo = saldo + @import WHERE id = @desti;

    INSERT INTO moviments (id_compte, id_client, import, saldo_resultant)
    SELECT id, @id_client, @import, saldo
    FROM comptes
    WHERE id = @desti;

    COMMIT;
    PRINT 'Transferència feta';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 -- encara hi ha una transacció oberta?
        ROLLBACK;
    THROW;
END CATCH;
```

</details>

<details>
<summary>Part 3: què ha passat?</summary>

Sense transacció, cada instrucció es confirma per separat (mode *autocommit*). Quan falla a mig camí, els diners ja han sortit del compte 1 i no han arribat mai al compte 3.

La consulta de comprovació diu `OK` perquè compara cada compte amb **els seus** moviments, i el compte 1 té tant la resta com el moviment anotats. En canvi, la suma de tots els saldos ha baixat: hem passat de 3800 € a 3700 €.

Amb la transacció, el `ROLLBACK` del `CATCH` desfà el que s'havia fet. És l'**atomicitat** de les propietats ACID.

</details>

<details>
<summary>Part 4: nivell d'aïllament</summary>

| Nivell | S'han fet les dues transferències? | S'ha respectat el límit? |
|--------|------------------------------------|--------------------------|
| `READ COMMITTED` | Sí | No: 1200 € |
| `REPEATABLE READ` | Sí | No: 1200 € |
| `SERIALIZABLE` | No, una falla amb un *deadlock* (error 1205) | Sí: 600 € |

Analitzem què llegeix la transacció i què ens pot canviar una altra transacció abans del `COMMIT`:

- **El saldo del compte d'origen.** És una fila que ja existeix. Amb `READ COMMITTED`, una altra transacció la podria modificar després de la nostra validació, i el saldo podria quedar negatiu. `REPEATABLE READ` ho evita.
- **La suma de moviments d'avui.** Aquí el problema són les files **noves**: una altra transacció hi pot inserir moviments que no hem sumat (**phantom read**). `REPEATABLE READ` no ho evita, perquè només bloqueja les files que ja s'han llegit. Cal `SERIALIZABLE`.

Per tant, el nivell adequat és **`SERIALIZABLE`**.

Per què apareix un *deadlock*? Les dues transaccions han llegit la taula `moviments` i n'han bloquejat el rang. Quan cadascuna hi vol inserir, ha d'esperar l'altra. SQL Server ho detecta, n'escull una com a víctima i la desfà. No és un error de programació: el que cal és **tornar a executar** la transacció que ha fallat. Si ho fas, ara la validació del límit diari l'aturarà correctament.

</details>

---

## Ampliació (sense solució)

1. Afegeix una taula `autoritzats` que indiqui quins clients poden operar amb cada compte. Afegeix la validació corresponent a la transacció.
2. El banc cobra una comissió de 0,50 € per transferència, que s'ingressa en un compte del mateix banc. La comissió no compta per al límit diari. Modifica la transacció. Quants moviments s'han d'anotar ara?

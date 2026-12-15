# Exercici 2: Resum de vendes

## Objectiu

Escriure amb T-SQL una transacció que **recalcula unes estadístiques** i triar un nivell d'aïllament que no molesti la resta d'usuaris. Com a l'exercici anterior, escriurem un *script*, sense procediment emmagatzemat.

| Fase | Temps orientatiu |
|------|------------------|
| Explicació del context i creació de les taules | 15 min |
| Part 1: validacions i accions | 30 min |
| Part 2: transacció | 15 min |
| Part 3: nivell d'aïllament | 25 min |
| Correcció | 20 min |

---

## Context

Una botiga en línia registra vendes contínuament. A l'oficina hi ha una pantalla (*dashboard*) que mostra les vendes del dia per categoria.

Calcular el resum cada cop que algú mira la pantalla seria massa lent. Per això, cada 5 minuts s'executa un script que:

- **Esborra** el resum que hi havia d'aquell dia.
- **Torna a calcular** el resum a partir de les vendes i el desa.
- **Anota** l'execució en una taula de registre (*log*), amb els totals.

La direcció ha posat dues condicions:

- La pantalla **no pot quedar mai buida** perquè l'script hagi fallat.
- El resum **no ha d'esperar** que acabin les vendes en curs. Si una xifra és lleugerament inexacta no passa res, perquè al cap de 5 minuts es torna a calcular.

## Taules

```sql
-- Només el primer cop:
CREATE DATABASE botiga;
```

```sql
USE botiga;

DROP TABLE IF EXISTS vendes;
DROP TABLE IF EXISTS resum_vendes;
DROP TABLE IF EXISTS execucions_resum;

CREATE TABLE vendes (
    id INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    moment DATETIME NOT NULL DEFAULT GETDATE(),
    categoria VARCHAR(50) NOT NULL,
    import DECIMAL(10, 2) NOT NULL
);

CREATE TABLE resum_vendes (
    dia DATE NOT NULL,
    categoria VARCHAR(50) NOT NULL,
    num_vendes INT NOT NULL,
    total DECIMAL(12, 2) NOT NULL,
    PRIMARY KEY (dia, categoria)
);

CREATE TABLE execucions_resum (
    id INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    moment DATETIME NOT NULL DEFAULT GETDATE(),
    dia DATE NOT NULL,
    num_vendes INT NOT NULL,
    total DECIMAL(12, 2) NOT NULL
);

INSERT INTO vendes (categoria, import) VALUES
('Llibres', 20),
('Llibres', 15),
('Música', 30),
('Jocs', 50),
('Jocs', 45);

-- Una venda d'ahir, que no ha de sortir al resum d'avui
INSERT INTO vendes (moment, categoria, import) VALUES
(DATEADD(DAY, -1, GETDATE()), 'Llibres', 99);
```

---

## Part 1: validacions i accions

Escriu un script amb una variable `@dia` de tipus `DATE`, que de moment serà la data d'avui, i un bloc `TRY ... CATCH`.

Validacions:

1. El dia no és del futur.
2. Hi ha alguna venda d'aquell dia.

Accions:

1. Esborrar de `resum_vendes` les files del dia.
2. Inserir a `resum_vendes` una fila per categoria, amb el nombre de vendes i l'import total.
3. Inserir una fila a `execucions_resum` amb el total de vendes i d'import del dia.

Resultat esperat a `resum_vendes`:

| categoria | num_vendes | total |
|-----------|------------|-------|
| Jocs | 2 | 95.00 |
| Llibres | 2 | 35.00 |
| Música | 1 | 30.00 |

I a `execucions_resum`, 5 vendes i un total de 160.00.

Executa l'script dues vegades seguides: el resum ha de ser el mateix i hi ha d'haver dues execucions anotades.

<details>
<summary>Pistes</summary>

- Pots inserir el resultat d'una consulta amb `INSERT INTO ... SELECT ... GROUP BY ...`.
- Les vendes del dia compleixen `moment >= @dia AND moment < DATEADD(DAY, 1, @dia)`.
- Per a l'acció 3, d'on és millor treure els totals: de `vendes` o de `resum_vendes`? Pensa què passa si entra una venda nova entre l'acció 2 i l'acció 3.

</details>

## Part 2: i si falla a mig camí?

1. Afegeix `RAISERROR('Fallada simulada', 16, 1);` entre l'acció 1 i l'acció 2 i executa l'script. Què mostraria ara la pantalla?
2. Treu la fallada i executa l'script perquè el resum torni a estar ple.
3. Converteix l'script en una transacció.
4. Torna a provar-ho amb la fallada simulada. El resum anterior s'ha de conservar.
5. Treu la fallada simulada.

## Part 3: nivell d'aïllament

Simularem una venda que encara no s'ha confirmat. Necessites dues finestres (dues connexions).

**Finestra 1:** comença una venda i deixa-la **a mitges**, sense `COMMIT`:

```sql
BEGIN TRANSACTION;

INSERT INTO vendes (categoria, import) VALUES ('Jocs', 1000);
```

**Finestra 2:** executa el teu script amb `READ COMMITTED`, que és el nivell per defecte.

1. Què passa? Compleix les condicions de la direcció?
2. Cancel·la l'execució de la finestra 2. Comprova amb `SELECT @@TRANCOUNT;` si hi ha quedat alguna transacció oberta. Si el resultat és més gran que 0, executa `ROLLBACK;`.
3. Canvia el nivell d'aïllament a `READ UNCOMMITTED` i torna a executar l'script. Què passa ara? Quin total surt a la categoria Jocs?
4. A la finestra 1, executa `ROLLBACK;`. La venda no s'ha arribat a fer mai. És correcte el resum? Com s'anomena aquesta anomalia?
5. Torna a executar l'script a la finestra 2. Què ha passat amb el resum?
6. Argumenta quin nivell d'aïllament triaries per a aquest script.

> **Nota:** si la base de dades té activada l'opció `READ_COMMITTED_SNAPSHOT`, el pas 1 no es quedarà esperant. A SQL Server està desactivada per defecte.

---

## Solució

<details>
<summary>Script complet</summary>

```sql
DECLARE @dia DATE = GETDATE();

SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;

BEGIN TRY
    BEGIN TRANSACTION;

    -- Validacions

    IF @dia > CAST(GETDATE() AS DATE)
        RAISERROR('El dia no pot ser del futur', 16, 1);

    IF NOT EXISTS (
        SELECT 1 FROM vendes
        WHERE moment >= @dia AND moment < DATEADD(DAY, 1, @dia)
    )
        RAISERROR('No hi ha vendes d''aquest dia', 16, 1);

    -- Accions

    DELETE FROM resum_vendes WHERE dia = @dia;

    INSERT INTO resum_vendes (dia, categoria, num_vendes, total)
    SELECT @dia, categoria, COUNT(*), SUM(import)
    FROM vendes
    WHERE moment >= @dia AND moment < DATEADD(DAY, 1, @dia)
    GROUP BY categoria;

    INSERT INTO execucions_resum (dia, num_vendes, total)
    SELECT @dia, SUM(num_vendes), SUM(total)
    FROM resum_vendes
    WHERE dia = @dia;

    COMMIT;
    PRINT 'Resum actualitzat';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 -- encara hi ha una transacció oberta?
        ROLLBACK;
    THROW;
END CATCH;
```

Els totals de `execucions_resum` surten de `resum_vendes` i no de `vendes`. Si tornéssim a llegir `vendes`, hi podria haver vendes noves i el registre no coincidiria amb el resum.

</details>

<details>
<summary>Part 2: què ha passat?</summary>

Sense transacció, el `DELETE` ja s'ha confirmat quan arriba la fallada, i la pantalla queda buida. Amb la transacció, el `ROLLBACK` recupera les files esborrades.

</details>

<details>
<summary>Part 3: nivell d'aïllament</summary>

1. Amb `READ COMMITTED`, l'script es queda **esperant** que acabi la venda de la finestra 1, perquè la fila nova té un bloqueig exclusiu. No compleix la segona condició.
2. En cancel·lar una execució, el `CATCH` no s'executa i la transacció pot quedar oberta. Per això cal comprovar-ho.
3. Amb `READ UNCOMMITTED`, l'script acaba de seguida. A Jocs surten 3 vendes i un total de 1095.00.
4. El resum és incorrecte: inclou una venda que no ha existit mai. És un **dirty read** (lectura bruta).
5. El resum s'ha corregit: Jocs torna a tenir 2 vendes i un total de 95.00.
6. **`READ UNCOMMITTED`** és acceptable en aquest cas perquè les dades són orientatives, es recalculen cada 5 minuts i és prioritari no haver d'esperar.

Fixa't en dues coses:

- `READ UNCOMMITTED` només relaxa les **lectures**. Les escriptures continuen fent bloquejos exclusius i la transacció continua sent **atòmica**: el `ROLLBACK` funciona igual.
- No serviria per a dades que han de ser exactes, com ara una factura o el tancament comptable.

</details>

---

## Ampliació (sense solució)

1. Afegeix a `resum_vendes` una columna amb l'import de la venda més alta de cada categoria i modifica l'script.
2. A final de mes, la botiga vol fer servir un script semblant per calcular els impostos que ha de pagar. Mantindries el mateix nivell d'aïllament? Argumenta-ho.
3. Compara els dos exercicis: per què un necessita `SERIALIZABLE` i l'altre pot treballar amb `READ UNCOMMITTED`?

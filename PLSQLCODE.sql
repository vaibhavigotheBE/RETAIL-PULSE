
SELECT
    table_name,
    column_id,
    column_name,
    data_type,
    data_length
FROM user_tab_columns
WHERE table_name IN (
    'DA_RAW_CUST_AZ12',
    'DA_RAW_CUST_INFO',
    'DA_RAW_LOC_A101',
    'DA_RAW_PRD_INFO',
    'DA_RAW_PX_CAT_G1V2',
    'DA_RAW_SALES_DETAILS'
)
ORDER BY table_name, column_id;

SELECT 'DA_RAW_CUST_AZ12' AS table_name, COUNT(*) AS total_rows FROM DA_RAW_CUST_AZ12
UNION ALL
SELECT 'DA_RAW_CUST_INFO', COUNT(*) FROM DA_RAW_CUST_INFO
UNION ALL
SELECT 'DA_RAW_LOC_A101', COUNT(*) FROM DA_RAW_LOC_A101
UNION ALL
SELECT 'DA_RAW_PRD_INFO', COUNT(*) FROM DA_RAW_PRD_INFO
UNION ALL
SELECT 'DA_RAW_PX_CAT_G1V2', COUNT(*) FROM DA_RAW_PX_CAT_G1V2
UNION ALL
SELECT 'DA_RAW_SALES_DETAILS', COUNT(*) FROM DA_RAW_SALES_DETAILS;


------------------------ VERSION
SELECT * FROM product_component_version;

----------------------------------------------------------------------- SILVER LAYER -------------------------------------------------------------------------------


-- ============================================
-- SILVER LAYER - ORACLE 10G
-- ============================================

CREATE TABLE SILVER_CRM_CUST_INFO (
    CST_ID              NUMBER(10),
    CST_KEY             VARCHAR2(50),
    CST_FIRSTNAME       VARCHAR2(100),
    CST_LASTNAME        VARCHAR2(100),
    CST_MARITAL_STATUS  VARCHAR2(50),
    CST_GNDR            VARCHAR2(50),
    CST_CREATE_DATE     DATE
);

CREATE TABLE SILVER_CRM_PRD_INFO (
    PRD_ID       NUMBER(10),
    CAT_ID       VARCHAR2(50),
    PRD_KEY      VARCHAR2(50),
    PRD_NM       VARCHAR2(150),
    PRD_COST     NUMBER(10),
    PRD_LINE     VARCHAR2(50),
    PRD_START_DT DATE,
    PRD_END_DT   DATE
);

CREATE TABLE SILVER_CRM_SALES_DETAILS (
    SLS_ORD_NUM  VARCHAR2(50),
    SLS_PRD_KEY  VARCHAR2(50),
    SLS_CUST_ID  NUMBER(10),
    SLS_ORDER_DT DATE,
    SLS_SHIP_DT  DATE,
    SLS_DUE_DT   DATE,
    SLS_SALES    NUMBER(12,2),
    SLS_QUANTITY NUMBER(10),
    SLS_PRICE    NUMBER(12,2)
);

CREATE TABLE SILVER_ERP_CUST_AZ12 (
    CID   VARCHAR2(50),
    BDATE DATE,
    GEN   VARCHAR2(50)
);

CREATE TABLE SILVER_ERP_LOC_A101 (
    CID   VARCHAR2(50),
    CNTRY VARCHAR2(100)
);

CREATE TABLE SILVER_ERP_PX_CAT_G1V2 (
    ID          VARCHAR2(50),
    CAT         VARCHAR2(100),
    SUBCAT      VARCHAR2(100),
    MAINTENANCE VARCHAR2(30)
);

------------------------------------------------------------------ VERIFYING SOURCE DATE FORMAT ------------------------------------------------------------
---------------------------------------------------------------------  CUSTOMER DATES ---------------------------------------------------------------------

SELECT BDATE
FROM DA_RAW_CUST_AZ12
WHERE ROWNUM <= 10;

SELECT CST_CREATE_DATE
FROM DA_RAW_CUST_INFO
WHERE ROWNUM <= 10;

-------------------------------------------------------------------- PRODUCT DATES ----------------------------------------------------------------------------

SELECT PRD_START_DT, PRD_END_DT
FROM DA_RAW_PRD_INFO
WHERE ROWNUM <= 10;

---------------------------------------------------------------------- SALES DATE AND NUMERIC COLUMNS ---------------------------------------------------------

SELECT
    SLS_ORDER_DT,
    SLS_SHIP_DT,
    SLS_DUE_DT,
    SLS_SALES,
    SLS_QUANTITY,
    SLS_PRICE
FROM DA_RAW_SALES_DETAILS
WHERE ROWNUM <= 10;

--------------------------------------------------------------------------------------------------------------------------------------------------------------------


CREATE OR REPLACE PROCEDURE LOAD_SILVER
AS
BEGIN

    DBMS_OUTPUT.PUT_LINE('================================');
    DBMS_OUTPUT.PUT_LINE('STARTING SILVER LAYER LOAD');
    DBMS_OUTPUT.PUT_LINE('================================');

    ---------------------------------------------------------- =========================================
    ---------------------------------------------------------------------- 1. CRM CUSTOMER INFO
    ---------------------------------------------------------- =========================================

    DELETE FROM SILVER_CRM_CUST_INFO;

    INSERT INTO SILVER_CRM_CUST_INFO
    (
        CST_ID, CST_KEY, CST_FIRSTNAME,
        CST_LASTNAME, CST_MARITAL_STATUS,
        CST_GNDR, CST_CREATE_DATE
    )
    SELECT
        TO_NUMBER(CST_ID),
        CST_KEY,
        TRIM(CST_FIRSTNAME),
        TRIM(CST_LASTNAME),

        CASE UPPER(TRIM(CST_MARITAL_STATUS))
            WHEN 'S' THEN 'Single'
            WHEN 'M' THEN 'Married'
            ELSE 'n/a'
        END,

        CASE UPPER(TRIM(CST_GNDR))
            WHEN 'F' THEN 'Female'
            WHEN 'M' THEN 'Male'
            ELSE 'n/a'
        END,

        TO_DATE(CST_CREATE_DATE, 'YYYY-MM-DD')

    FROM
    (
        SELECT A.*,
               ROW_NUMBER() OVER
               (
                   PARTITION BY CST_ID
                   ORDER BY TO_DATE(CST_CREATE_DATE,'YYYY-MM-DD') DESC
               ) RN
        FROM DA_RAW_CUST_INFO A
        WHERE CST_ID IS NOT NULL
          AND REGEXP_LIKE(TRIM(CST_ID), '^[0-9]+$')
    )
    WHERE RN = 1;

    DBMS_OUTPUT.PUT_LINE('Customer Info Loaded');


   ----------------------------------------------------------------- -- =========================================
    ------------------------------------------------------------------------------- 2. CRM PRODUCT INFO
    ------------------------------------------------------------------- =========================================

    DELETE FROM SILVER_CRM_PRD_INFO;

    INSERT INTO SILVER_CRM_PRD_INFO
    (
        PRD_ID, CAT_ID, PRD_KEY, PRD_NM,
        PRD_COST, PRD_LINE, PRD_START_DT, PRD_END_DT
    )
    SELECT
        TO_NUMBER(PRD_ID),

        REPLACE(SUBSTR(PRD_KEY,1,5),'-','_'),

        SUBSTR(PRD_KEY,7),

        PRD_NM,

        NVL(TO_NUMBER(NULLIF(TRIM(PRD_COST),'')),0),

        CASE UPPER(TRIM(PRD_LINE))
            WHEN 'M' THEN 'Mountain'
            WHEN 'R' THEN 'Road'
            WHEN 'S' THEN 'Other Sales'
            WHEN 'T' THEN 'Touring'
            ELSE 'n/a'
        END,

        START_DATE,

        NEXT_START_DATE - 1

    FROM
    (
        SELECT P.*,

               TO_DATE(PRD_START_DT,'YYYY-MM-DD') START_DATE,

               LEAD(TO_DATE(PRD_START_DT,'YYYY-MM-DD'))
               OVER
               (
                   PARTITION BY PRD_KEY
                   ORDER BY TO_DATE(PRD_START_DT,'YYYY-MM-DD')
               ) NEXT_START_DATE

        FROM DA_RAW_PRD_INFO P
        WHERE REGEXP_LIKE(TRIM(PRD_ID),'^[0-9]+$')
    );

    DBMS_OUTPUT.PUT_LINE('Product Info Loaded');


    ----------------------------------------------------------------------- =========================================
    --------------------------------------------------------------------------------- 3. CRM SALES DETAILS
    ----------------------------------------------------------------------- =========================================

    DELETE FROM SILVER_CRM_SALES_DETAILS;

    INSERT INTO SILVER_CRM_SALES_DETAILS
    (
        SLS_ORD_NUM, SLS_PRD_KEY, SLS_CUST_ID,
        SLS_ORDER_DT, SLS_SHIP_DT, SLS_DUE_DT,
        SLS_SALES, SLS_QUANTITY, SLS_PRICE
    )
    SELECT
        SLS_ORD_NUM,
        SLS_PRD_KEY,
        CUST_ID,

        CASE
            WHEN ORDER_DT IS NULL OR LENGTH(ORDER_DT) <> 8
              OR ORDER_DT = '00000000'
            THEN NULL
            ELSE TO_DATE(ORDER_DT,'YYYYMMDD')
        END,

        CASE
            WHEN SHIP_DT IS NULL OR LENGTH(SHIP_DT) <> 8
              OR SHIP_DT = '00000000'
            THEN NULL
            ELSE TO_DATE(SHIP_DT,'YYYYMMDD')
        END,

        CASE
            WHEN DUE_DT IS NULL OR LENGTH(DUE_DT) <> 8
              OR DUE_DT = '00000000'
            THEN NULL
            ELSE TO_DATE(DUE_DT,'YYYYMMDD')
        END,

        CASE
            WHEN SALES IS NULL OR SALES <= 0
              OR SALES <> QUANTITY * ABS(PRICE)
            THEN QUANTITY * ABS(PRICE)
            ELSE SALES
        END,

        QUANTITY,

        CASE
            WHEN PRICE IS NULL OR PRICE <= 0
            THEN SALES / NULLIF(QUANTITY,0)
            ELSE PRICE
        END

    FROM
    (
        SELECT
            SLS_ORD_NUM,
            SLS_PRD_KEY,

            CASE
                WHEN REGEXP_LIKE(TRIM(SLS_CUST_ID),'^[0-9]+$')
                THEN TO_NUMBER(SLS_CUST_ID)
                ELSE NULL
            END CUST_ID,

            TRIM(SLS_ORDER_DT) ORDER_DT,
            TRIM(SLS_SHIP_DT) SHIP_DT,
            TRIM(SLS_DUE_DT) DUE_DT,

            TO_NUMBER(NULLIF(TRIM(SLS_SALES),'')) SALES,
            TO_NUMBER(NULLIF(TRIM(SLS_QUANTITY),'')) QUANTITY,
            TO_NUMBER(NULLIF(TRIM(SLS_PRICE),'')) PRICE

        FROM DA_RAW_SALES_DETAILS
    );


    DBMS_OUTPUT.PUT_LINE('Sales Details Loaded');


    --------------------------------------------------------------------- =========================================
    -------------------------------------------------------------------------------- 4. ERP CUSTOMER AZ12
    --------------------------------------------------------------------- =========================================

    DELETE FROM SILVER_ERP_CUST_AZ12;

    INSERT INTO SILVER_ERP_CUST_AZ12
    (
        CID, BDATE, GEN
    )
    SELECT
        CASE
            WHEN CID LIKE 'NAS%'
            THEN SUBSTR(CID,4)
            ELSE CID
        END,

        CASE
            WHEN TO_DATE(BDATE,'YYYY-MM-DD') > SYSDATE
            THEN NULL
            ELSE TO_DATE(BDATE,'YYYY-MM-DD')
        END,

        CASE
            WHEN UPPER(TRIM(GEN)) IN ('F','FEMALE')
            THEN 'Female'

            WHEN UPPER(TRIM(GEN)) IN ('M','MALE')
            THEN 'Male'

            ELSE 'n/a'
        END

    FROM DA_RAW_CUST_AZ12;


    DBMS_OUTPUT.PUT_LINE('ERP Customer Loaded');


    --------------------------------------------------------------- =========================================
    ------------------------------------------------------------------------ 5. ERP LOCATION A101
    ---------------------------------------------------------------- =========================================

    DELETE FROM SILVER_ERP_LOC_A101;

    INSERT INTO SILVER_ERP_LOC_A101
    (
        CID, CNTRY
    )
    SELECT
        REPLACE(CID,'-',''),

        CASE
            WHEN TRIM(CNTRY) = 'DE'
            THEN 'Germany'

            WHEN TRIM(CNTRY) IN ('US','USA')
            THEN 'United States'

            WHEN TRIM(CNTRY) IS NULL
            THEN 'n/a'

            ELSE TRIM(CNTRY)
        END

    FROM DA_RAW_LOC_A101;


    DBMS_OUTPUT.PUT_LINE('ERP Location Loaded');


    --------------------------------------------------------------------- =========================================
    ----------------------------------------------------------------------------- 6. ERP PRODUCT CATEGORY
    --------------------------------------------------------------------- =========================================

    DELETE FROM SILVER_ERP_PX_CAT_G1V2;

    INSERT INTO SILVER_ERP_PX_CAT_G1V2
    (
        ID, CAT, SUBCAT, MAINTENANCE
    )
    SELECT
        ID, CAT, SUBCAT, MAINTENANCE
    FROM DA_RAW_PX_CAT_G1V2;


    DBMS_OUTPUT.PUT_LINE('ERP Category Loaded');


    ---------------------------------------------------------------------- =========================================
    ------------------------------------------------------------------------------------------ COMPLETED
    ---------------------------------------------------------------------- =========================================

    DBMS_OUTPUT.PUT_LINE('================================');
    DBMS_OUTPUT.PUT_LINE('SILVER LAYER LOAD COMPLETED');
    DBMS_OUTPUT.PUT_LINE('================================');

EXCEPTION
    WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('ERROR IN SILVER LOAD');
        DBMS_OUTPUT.PUT_LINE(SQLERRM);
        RAISE;

END LOAD_SILVER;
/

--======================================================================= SILVER LAYER LOAD PROCEDURE END ======================================================================
--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
SET SERVEROUTPUT ON; -- DONT GIVE OP
EXEC LOAD_SILVER;
COMMIT;

------------------------------------------------------------------------------CHECKING SILVER LAYER DATA ---------------------------------------------------------------------
SELECT 'CUSTOMERS' TABLE_NAME, COUNT(*) TOTAL_ROWS
FROM SILVER_CRM_CUST_INFO

UNION ALL

SELECT 'PRODUCTS', COUNT(*)
FROM SILVER_CRM_PRD_INFO

UNION ALL

SELECT 'SALES', COUNT(*)
FROM SILVER_CRM_SALES_DETAILS

UNION ALL

SELECT 'CUSTOMER AZ12', COUNT(*)
FROM SILVER_ERP_CUST_AZ12

UNION ALL

SELECT 'LOCATION', COUNT(*)
FROM SILVER_ERP_LOC_A101

UNION ALL

SELECT 'CATEGORY', COUNT(*)
FROM SILVER_ERP_PX_CAT_G1V2;

SELECT * FROM SILVER_CRM_CUST_INFO WHERE ROWNUM <= 5;

SELECT * FROM SILVER_CRM_PRD_INFO WHERE ROWNUM <= 5;

SELECT * FROM SILVER_CRM_SALES_DETAILS WHERE ROWNUM <= 5;
--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

--===============================================================================GOLD LAYER DATA LOADING -----------------------------------------------------------------------
/* GOLD_DIM_CUSTOMERS
This combines:
- SILVER_CRM_CUST_INFO
- SILVER_ERP_CUST_AZ12
- SILVER_ERP_LOC_A101


GOLD_DIM_PRODUCTS
This combines:
- SILVER_CRM_PRD_INFO
- SILVER_ERP_PX_CAT_G1V2


GOLD_FACT_SALES
This combines:
- SILVER_CRM_SALES_DETAILS
- GOLD_DIM_PRODUCTS
- GOLD_DIM_CUSTOMERS

*/

--  ------------------------------------------------------------- GOLD_DIM_CUSTOMERS VIEW GOLD LAYER

CREATE OR REPLACE VIEW GOLD_DIM_CUSTOMERS AS

SELECT
    ROW_NUMBER() OVER (ORDER BY CI.CST_ID) AS CUSTOMER_KEY,

    CI.CST_ID AS CUSTOMER_ID,
    CI.CST_KEY AS CUSTOMER_NUMBER,
    CI.CST_FIRSTNAME AS FIRST_NAME,
    CI.CST_LASTNAME AS LAST_NAME,

    LA.CNTRY AS COUNTRY,

    CI.CST_MARITAL_STATUS AS MARITAL_STATUS,

    CASE
        WHEN CI.CST_GNDR <> 'n/a'
        THEN CI.CST_GNDR
        ELSE NVL(CA.GEN,'n/a')
    END AS GENDER,

    CA.BDATE AS BIRTHDAY,
    CI.CST_CREATE_DATE AS CREATE_DATE

FROM SILVER_CRM_CUST_INFO CI

LEFT JOIN SILVER_ERP_CUST_AZ12 CA
    ON CI.CST_KEY = CA.CID

LEFT JOIN SILVER_ERP_LOC_A101 LA
    ON CI.CST_KEY = LA.CID;

-----------------------------------------------------------------------------  GOLD_DIM_PRODUCTS VIEW --------------------------------------------------------------------

CREATE OR REPLACE VIEW GOLD_DIM_PRODUCTS AS

SELECT
    ROW_NUMBER() OVER (
        ORDER BY PN.PRD_START_DT, PN.PRD_KEY
    ) AS PRODUCT_KEY,

    PN.PRD_ID AS PRODUCT_ID,
    PN.PRD_KEY AS PRODUCT_NUMBER,
    PN.PRD_NM AS PRODUCT_NAME,

    PN.CAT_ID AS CATEGORY_ID,

    PC.CAT AS CATEGORY,
    PC.SUBCAT AS SUBCATEGORY,
    PC.MAINTENANCE,

    PN.PRD_COST AS COST,
    PN.PRD_LINE AS PRODUCT_LINE,
    PN.PRD_START_DT AS START_DATE

FROM SILVER_CRM_PRD_INFO PN

LEFT JOIN SILVER_ERP_PX_CAT_G1V2 PC
    ON PN.CAT_ID = PC.ID

WHERE PN.PRD_END_DT IS NULL;

----------------------------------------------------------------------------- GOLD_FACT_SALES VIEW -------------------------------------------------------------------------------


CREATE OR REPLACE VIEW GOLD_FACT_SALES AS

SELECT
    SD.SLS_ORD_NUM AS ORDER_NUMBER,

    PR.PRODUCT_KEY,
    CU.CUSTOMER_KEY,

    SD.SLS_ORDER_DT AS ORDER_DATE,
    SD.SLS_SHIP_DT AS SHIP_DATE,
    SD.SLS_DUE_DT AS DUE_DATE,

    SD.SLS_SALES AS SALES_AMOUNT,
    SD.SLS_QUANTITY AS QUANTITY,
    SD.SLS_PRICE AS PRICE

FROM SILVER_CRM_SALES_DETAILS SD

LEFT JOIN GOLD_DIM_PRODUCTS PR
    ON SD.SLS_PRD_KEY = PR.PRODUCT_NUMBER

LEFT JOIN GOLD_DIM_CUSTOMERS CU
    ON SD.SLS_CUST_ID = CU.CUSTOMER_ID;


--================================================================== VERIFYING GOLD LAYER VIEWS ================================================================================
-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
--=============================================================================================================================================================================

SELECT * FROM GOLD_DIM_CUSTOMERS
WHERE ROWNUM <= 10;

SELECT * FROM GOLD_DIM_PRODUCTS
WHERE ROWNUM <= 10;

SELECT * FROM GOLD_FACT_SALES
WHERE ROWNUM <= 10;

-------------------CHECKING RECORDS COUNT

SELECT 'GOLD_DIM_CUSTOMERS' AS TABLE_NAME,
       COUNT(*) AS TOTAL_ROWS
FROM GOLD_DIM_CUSTOMERS

UNION ALL

SELECT 'GOLD_DIM_PRODUCTS', COUNT(*)
FROM GOLD_DIM_PRODUCTS

UNION ALL

SELECT 'GOLD_FACT_SALES', COUNT(*)
FROM GOLD_FACT_SALES;

--=================================================================== GOLD LAYER VALIDATION ====================================================================================

-- 1. Check duplicate customer keys
SELECT CUSTOMER_KEY, COUNT(*)
FROM GOLD_DIM_CUSTOMERS
GROUP BY CUSTOMER_KEY
HAVING COUNT(*) > 1;

-- 2. Check duplicate product keys
SELECT PRODUCT_KEY, COUNT(*)
FROM GOLD_DIM_PRODUCTS
GROUP BY PRODUCT_KEY
HAVING COUNT(*) > 1;

-- 3. Check sales with missing product keys
SELECT COUNT(*)
FROM GOLD_FACT_SALES
WHERE PRODUCT_KEY IS NULL;

-- 4. Check sales with missing customer keys
SELECT COUNT(*)
FROM GOLD_FACT_SALES
WHERE CUSTOMER_KEY IS NULL;

-- 5. Check total sales
SELECT SUM(SALES_AMOUNT) AS TOTAL_SALES,
       SUM(QUANTITY) AS TOTAL_QUANTITY
FROM GOLD_FACT_SALES;

--
SELECT *
FROM GOLD_FACT_SALES F
LEFT JOIN GOLD_DIM_CUSTOMERS C
    ON F.CUSTOMER_KEY = C.CUSTOMER_KEY
LEFT JOIN GOLD_DIM_PRODUCTS P
    ON P.PRODUCT_KEY = F.PRODUCT_KEY
WHERE P.PRODUCT_KEY IS NULL
   OR C.CUSTOMER_KEY IS NULL;
--====================================================================== SILVER LAYER QUALITY CHECK ===========================================================================
-- 1. Duplicate customer IDs
SELECT CST_ID, COUNT(*)
FROM SILVER_CRM_CUST_INFO
GROUP BY CST_ID
HAVING COUNT(*) > 1;

-- 2. Duplicate product keys
SELECT PRD_ID, COUNT(*)
FROM SILVER_CRM_PRD_INFO
GROUP BY PRD_ID
HAVING COUNT(*) > 1 OR PRD_ID IS NULL;

-- 3. Invalid customer names
SELECT COUNT(*)
FROM SILVER_CRM_CUST_INFO
WHERE CST_FIRSTNAME IS NULL
   OR CST_LASTNAME IS NULL;

-- 4. Negative product costs
SELECT COUNT(*)
FROM SILVER_CRM_PRD_INFO
WHERE PRD_COST < 0;

-- 5. Invalid sales amounts
SELECT COUNT(*)
FROM SILVER_CRM_SALES_DETAILS
WHERE SLS_SALES < 0
   OR SLS_QUANTITY <= 0
   OR SLS_PRICE < 0;
   
-- customer checks
-- Unwanted spaces in first name
SELECT CST_FIRSTNAME
FROM SILVER_CRM_CUST_INFO
WHERE CST_FIRSTNAME <> TRIM(CST_FIRSTNAME);

-- Unwanted spaces in last name
SELECT CST_LASTNAME
FROM SILVER_CRM_CUST_INFO
WHERE CST_LASTNAME <> TRIM(CST_LASTNAME);

-- Gender standardization
SELECT DISTINCT CST_GNDR
FROM SILVER_CRM_CUST_INFO;

---product checks

-- Unwanted spaces in product name
SELECT PRD_NM
FROM SILVER_CRM_PRD_INFO
WHERE PRD_NM <> TRIM(PRD_NM);

-- Negative or NULL product cost
SELECT PRD_COST
FROM SILVER_CRM_PRD_INFO
WHERE PRD_COST < 0
   OR PRD_COST IS NULL;

-- Product line standardization
SELECT DISTINCT PRD_LINE
FROM SILVER_CRM_PRD_INFO;

-- Invalid date orders
SELECT *
FROM SILVER_CRM_PRD_INFO
WHERE PRD_END_DT < PRD_START_DT;

-- PRODUCT CHECKS

-- Unwanted spaces in product name
SELECT PRD_NM
FROM SILVER_CRM_PRD_INFO
WHERE PRD_NM <> TRIM(PRD_NM);

-- Negative or NULL product cost
SELECT PRD_COST
FROM SILVER_CRM_PRD_INFO
WHERE PRD_COST < 0
   OR PRD_COST IS NULL;

-- Product line standardization
SELECT DISTINCT PRD_LINE
FROM SILVER_CRM_PRD_INFO;

-- Invalid date orders
SELECT *
FROM SILVER_CRM_PRD_INFO
WHERE PRD_END_DT < PRD_START_DT;

-- SALES CHECKS

-- Invalid date orders
SELECT *
FROM SILVER_CRM_SALES_DETAILS
WHERE SLS_ORDER_DT > SLS_SHIP_DT
   OR SLS_ORDER_DT > SLS_DUE_DT;

-- Sales consistency
SELECT DISTINCT
       SLS_SALES,
       SLS_QUANTITY,
       SLS_PRICE
FROM SILVER_CRM_SALES_DETAILS
WHERE SLS_SALES <> SLS_QUANTITY * SLS_PRICE
   OR SLS_SALES IS NULL
   OR SLS_QUANTITY IS NULL
   OR SLS_PRICE IS NULL
   OR SLS_SALES <= 0
   OR SLS_QUANTITY <= 0
   OR SLS_PRICE <= 0
ORDER BY SLS_SALES, SLS_QUANTITY, SLS_PRICE;

-- ERP CUSTOMER CHECKS

-- Future birth dates
SELECT CID
FROM SILVER_ERP_CUST_AZ12
WHERE BDATE > SYSDATE;

-- Gender standardization
SELECT DISTINCT GEN
FROM SILVER_ERP_CUST_AZ12;

--ERP LOCATION CHECKS
SELECT DISTINCT CNTRY
FROM SILVER_ERP_LOC_A101
ORDER BY CNTRY;

-- ERP product category checks
-- Unwanted spaces
SELECT *
FROM SILVER_ERP_PX_CAT_G1V2
WHERE CAT <> TRIM(CAT)
   OR SUBCAT <> TRIM(SUBCAT)
   OR MAINTENANCE <> TRIM(MAINTENANCE);

-- Standardization
SELECT DISTINCT CAT FROM SILVER_ERP_PX_CAT_G1V2;

SELECT DISTINCT SUBCAT FROM SILVER_ERP_PX_CAT_G1V2;

SELECT DISTINCT MAINTENANCE FROM SILVER_ERP_PX_CAT_G1V2;

--===========================================================================  DATA VALIDATION FINISH ==========================================================================
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
--================================================================================================================================================================================


-- ================================================================
-- PROJECT: DATA WAREHOUSE - BUSINESS ANALYTICS
-- DATABASE: ORACLE 10g XE
-- LAYER: GOLD
--
-- GOLD VIEWS:
-- 1. GOLD_DIM_CUSTOMERS
-- 2. GOLD_DIM_PRODUCTS
-- 3. GOLD_FACT_SALES
--
-- TOTAL ANALYTICAL QUERIES: 15
-- ================================================================


-- ================================================================
-- 01. CUSTOMER DISTRIBUTION BY COUNTRY
-- Business Question:
-- How many customers are located in each country?
-- Objective:
-- Identify geographical distribution of customers.
-- ================================================================

SELECT
    COUNTRY,
    COUNT(*) AS TOTAL_CUSTOMERS
FROM GOLD_DIM_CUSTOMERS
GROUP BY COUNTRY
ORDER BY TOTAL_CUSTOMERS DESC;


-- ================================================================
-- 02. CUSTOMER DISTRIBUTION BY GENDER
-- Business Question:
-- How many male and female customers are there?
-- Objective:
-- Understand customer distribution by gender.
-- ================================================================

SELECT
    GENDER,
    COUNT(*) AS TOTAL_CUSTOMERS
FROM GOLD_DIM_CUSTOMERS
GROUP BY GENDER
ORDER BY TOTAL_CUSTOMERS DESC;


-- ================================================================
-- 03. CUSTOMER DISTRIBUTION BY MARITAL STATUS
-- Business Question:
-- How many customers are married and single?
-- Objective:
-- Analyze customers based on marital status.
-- ================================================================

SELECT
    MARITAL_STATUS,
    COUNT(*) AS TOTAL_CUSTOMERS
FROM GOLD_DIM_CUSTOMERS
GROUP BY MARITAL_STATUS
ORDER BY TOTAL_CUSTOMERS DESC;


-- ================================================================
-- 04. PRODUCT DISTRIBUTION BY CATEGORY
-- Business Question:
-- How many products are available in each category?
-- Objective:
-- Understand the company's product portfolio.
-- ================================================================

SELECT
    CATEGORY,
    COUNT(*) AS TOTAL_PRODUCTS
FROM GOLD_DIM_PRODUCTS
GROUP BY CATEGORY
ORDER BY TOTAL_PRODUCTS DESC;


-- ================================================================
-- 05. PRODUCT DISTRIBUTION BY PRODUCT LINE
-- Business Question:
-- How many products belong to each product line?
-- Objective:
-- Analyze product distribution across product lines.
-- ================================================================

SELECT
    PRODUCT_LINE,
    COUNT(*) AS TOTAL_PRODUCTS
FROM GOLD_DIM_PRODUCTS
GROUP BY PRODUCT_LINE
ORDER BY TOTAL_PRODUCTS DESC;


-- ================================================================
-- 06. TOTAL SALES REVENUE
-- Business Question:
-- What is the total revenue generated from all sales?
-- Objective:
-- Calculate overall business revenue.
-- ================================================================

SELECT
    SUM(SALES_AMOUNT) AS TOTAL_REVENUE
FROM GOLD_FACT_SALES;


-- ================================================================
-- 07. TOTAL QUANTITY SOLD
-- Business Question:
-- What is the total quantity of products sold?
-- Objective:
-- Measure overall sales volume.
-- ================================================================

SELECT
    SUM(QUANTITY) AS TOTAL_QUANTITY_SOLD
FROM GOLD_FACT_SALES;


-- ================================================================
-- 08. TOTAL NUMBER OF ORDERS
-- Business Question:
-- How many unique sales orders have been placed?
-- Objective:
-- Calculate the total number of distinct orders.
-- ================================================================

SELECT
    COUNT(DISTINCT ORDER_NUMBER) AS TOTAL_ORDERS
FROM GOLD_FACT_SALES;


-- ================================================================
-- 09. TOTAL REVENUE BY COUNTRY
-- Business Question:
-- Which countries generate the highest sales revenue?
-- Objective:
-- Identify the strongest geographical markets.
-- ================================================================

SELECT
    C.COUNTRY,
    SUM(S.SALES_AMOUNT) AS TOTAL_REVENUE
FROM GOLD_FACT_SALES S
JOIN GOLD_DIM_CUSTOMERS C
    ON S.CUSTOMER_KEY = C.CUSTOMER_KEY
GROUP BY C.COUNTRY
ORDER BY TOTAL_REVENUE DESC;


-- ================================================================
-- 10. TOTAL REVENUE BY PRODUCT CATEGORY
-- Business Question:
-- Which product categories generate the highest revenue?
-- Objective:
-- Identify the top revenue-generating categories.
-- ================================================================

SELECT
    P.CATEGORY,
    SUM(S.SALES_AMOUNT) AS TOTAL_REVENUE
FROM GOLD_FACT_SALES S
JOIN GOLD_DIM_PRODUCTS P
    ON S.PRODUCT_KEY = P.PRODUCT_KEY
GROUP BY P.CATEGORY
ORDER BY TOTAL_REVENUE DESC;


-- ================================================================
-- 11. TOTAL REVENUE BY PRODUCT LINE
-- Business Question:
-- Which product lines generate the highest sales revenue?
-- Objective:
-- Compare revenue across different product lines.
-- ================================================================

SELECT
    P.PRODUCT_LINE,
    SUM(S.SALES_AMOUNT) AS TOTAL_REVENUE
FROM GOLD_FACT_SALES S
JOIN GOLD_DIM_PRODUCTS P
    ON S.PRODUCT_KEY = P.PRODUCT_KEY
GROUP BY P.PRODUCT_LINE
ORDER BY TOTAL_REVENUE DESC;


-- ================================================================
-- 12. TOP 10 PRODUCTS BY TOTAL REVENUE
-- Business Question:
-- Which 10 products generate the highest sales revenue?
-- Objective:
-- Identify the best revenue-generating products.
-- ================================================================

SELECT *
FROM (
    SELECT
        P.PRODUCT_NAME,
        SUM(S.SALES_AMOUNT) AS TOTAL_REVENUE
    FROM GOLD_FACT_SALES S
    JOIN GOLD_DIM_PRODUCTS P
        ON S.PRODUCT_KEY = P.PRODUCT_KEY
    GROUP BY P.PRODUCT_NAME
    ORDER BY TOTAL_REVENUE DESC
)
WHERE ROWNUM <= 10;


-- ================================================================
-- 13. TOP 10 CUSTOMERS BY TOTAL REVENUE
-- Business Question:
-- Who are the top 10 customers contributing the highest revenue?
-- Objective:
-- Identify high-value customers.
-- ================================================================

SELECT *
FROM (
    SELECT
        C.CUSTOMER_KEY,
        C.FIRST_NAME || ' ' || C.LAST_NAME AS CUSTOMER_NAME,
        SUM(S.SALES_AMOUNT) AS TOTAL_REVENUE
    FROM GOLD_FACT_SALES S
    JOIN GOLD_DIM_CUSTOMERS C
        ON S.CUSTOMER_KEY = C.CUSTOMER_KEY
    GROUP BY
        C.CUSTOMER_KEY,
        C.FIRST_NAME,
        C.LAST_NAME
    ORDER BY TOTAL_REVENUE DESC
)
WHERE ROWNUM <= 10;


-- ================================================================
-- 14. YEARLY SALES REVENUE ANALYSIS
-- Business Question:
-- How does sales revenue vary from year to year?
-- Objective:
-- Identify annual revenue trends and business growth.
-- ================================================================

SELECT
    EXTRACT(YEAR FROM ORDER_DATE) AS SALES_YEAR,
    SUM(SALES_AMOUNT) AS TOTAL_REVENUE
FROM GOLD_FACT_SALES
GROUP BY EXTRACT(YEAR FROM ORDER_DATE)
ORDER BY SALES_YEAR;


-- ================================================================
-- 15. MONTHLY SALES REVENUE ANALYSIS
-- Business Question:
-- How does sales revenue vary across different months?
-- Objective:
-- Identify monthly sales trends and seasonal patterns.
-- ================================================================

SELECT
    EXTRACT(YEAR FROM ORDER_DATE) AS SALES_YEAR,
    EXTRACT(MONTH FROM ORDER_DATE) AS SALES_MONTH,
    SUM(SALES_AMOUNT) AS TOTAL_REVENUE
FROM GOLD_FACT_SALES
WHERE ORDER_DATE IS NOT NULL
GROUP BY
    EXTRACT(YEAR FROM ORDER_DATE),
    EXTRACT(MONTH FROM ORDER_DATE)
ORDER BY
    SALES_YEAR,
    SALES_MONTH;


-- ================================================================
-- END OF GOLD LAYER BUSINESS ANALYTICS
-- TOTAL QUERIES: 15
-- ================================================================

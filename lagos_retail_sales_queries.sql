/* =====================================================================
   Lagos Retail Sales Analysis: SQL Queries
   ---------------------------------------------------------------------
   Database : Chinook (SQLite)
   Source   : https://github.com/lerocha/chinook-database
   Scope    : Benchmark study. Chinook has no Lagos customers, so these
              queries analyse a sample store as a market-entry benchmark.

   Contents (query numbers match the 10 business questions in README.md)
     Q1   Revenue baseline
     Q2   Revenue over time, with running total       [window function]
     Q3   Top countries, ranked                        [window function]
     Q4   Top 10 customers by lifetime spend
     Q5   Repeat buyers                                [GROUP BY + HAVING]
     Q6   Genre performance                            [GROUP BY + HAVING]
     Q7   Top 10 artists by revenue
     Q8   Top 10 best-selling tracks
     Q9   Tracks that never sold                       [LEFT JOIN]
     Q10  Sales rep performance                        [LEFT + SELF JOIN]
   ===================================================================== */


/* ---------------------------------------------------------------------
   Q1. How much total revenue did the store make, and across how many
       invoices?
   Techniques: aggregates (COUNT, SUM, AVG, MIN, MAX), COUNT(DISTINCT)
   --------------------------------------------------------------------- */
SELECT
    COUNT(*)                     AS total_invoices,
    COUNT(DISTINCT CustomerId)   AS customers,
    ROUND(SUM(Total), 2)         AS total_revenue,
    ROUND(AVG(Total), 2)         AS avg_invoice_value,
    MIN(InvoiceDate)             AS first_sale,
    MAX(InvoiceDate)             AS last_sale
FROM Invoice;


/* ---------------------------------------------------------------------
   Q2. How do sales change over time?
   Techniques: CTE, GROUP BY, window function (running total with
               SUM() OVER)
   --------------------------------------------------------------------- */
WITH yearly_revenue AS (
    SELECT
        STRFTIME('%Y', InvoiceDate)  AS sales_year,
        COUNT(*)                     AS invoices,
        SUM(Total)                   AS revenue
    FROM Invoice
    GROUP BY STRFTIME('%Y', InvoiceDate)
)
SELECT
    sales_year,
    invoices,
    ROUND(revenue, 2) AS revenue,
    ROUND(SUM(revenue) OVER (
              ORDER BY sales_year
              ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
          ), 2)       AS running_total_revenue
FROM yearly_revenue
ORDER BY sales_year;


/* ---------------------------------------------------------------------
   Q3. Which countries bring in the most money?
   Techniques: INNER JOIN, GROUP BY, window function (RANK),
               ORDER BY + LIMIT (top N)
   --------------------------------------------------------------------- */
SELECT
    RANK() OVER (ORDER BY SUM(i.Total) DESC) AS revenue_rank,
    c.Country,
    COUNT(DISTINCT c.CustomerId)             AS customers,
    ROUND(SUM(i.Total), 2)                   AS revenue
FROM Customer AS c
INNER JOIN Invoice AS i
    ON i.CustomerId = c.CustomerId
GROUP BY c.Country
ORDER BY revenue_rank
LIMIT 10;


/* ---------------------------------------------------------------------
   Q4. Who are the top 10 spending customers?
   Techniques: INNER JOIN, GROUP BY, ORDER BY + LIMIT (top N)
   --------------------------------------------------------------------- */
SELECT
    c.CustomerId,
    c.FirstName || ' ' || c.LastName AS customer,
    c.Country,
    ROUND(SUM(i.Total), 2)           AS total_spent
FROM Customer AS c
INNER JOIN Invoice AS i
    ON i.CustomerId = c.CustomerId
GROUP BY c.CustomerId, customer, c.Country
ORDER BY total_spent DESC
LIMIT 10;


/* ---------------------------------------------------------------------
   Q5. Who buys most often, and does frequent mean high-spending?
   Techniques: INNER JOIN, GROUP BY + HAVING, aggregates
   Note: most Chinook customers have about 7 invoices, so adjust the
         HAVING threshold if the result is too broad.
   --------------------------------------------------------------------- */
SELECT
    c.CustomerId,
    c.FirstName || ' ' || c.LastName AS customer,
    COUNT(i.InvoiceId)               AS purchases,
    ROUND(SUM(i.Total), 2)           AS total_spent,
    ROUND(AVG(i.Total), 2)           AS avg_order_value
FROM Customer AS c
INNER JOIN Invoice AS i
    ON i.CustomerId = c.CustomerId
GROUP BY c.CustomerId, customer
HAVING COUNT(i.InvoiceId) >= 7
ORDER BY purchases DESC, total_spent DESC;


/* ---------------------------------------------------------------------
   Q6. Which genres earn the most?
   Techniques: INNER JOIN (3 tables), GROUP BY + HAVING, aggregates
   --------------------------------------------------------------------- */
SELECT
    g.Name                                     AS genre,
    SUM(il.Quantity)                           AS units_sold,
    ROUND(SUM(il.UnitPrice * il.Quantity), 2)  AS revenue
FROM InvoiceLine AS il
INNER JOIN Track AS t
    ON t.TrackId = il.TrackId
INNER JOIN Genre AS g
    ON g.GenreId = t.GenreId
GROUP BY g.GenreId, g.Name
HAVING SUM(il.Quantity) > 50
ORDER BY revenue DESC;


/* ---------------------------------------------------------------------
   Q7. Which artists earn the most?
   Techniques: INNER JOIN (4 tables), GROUP BY, ORDER BY + LIMIT (top N)
   --------------------------------------------------------------------- */
SELECT
    ar.Name                                    AS artist,
    SUM(il.Quantity)                           AS units_sold,
    ROUND(SUM(il.UnitPrice * il.Quantity), 2)  AS revenue
FROM InvoiceLine AS il
INNER JOIN Track  AS t  ON t.TrackId   = il.TrackId
INNER JOIN Album  AS al ON al.AlbumId  = t.AlbumId
INNER JOIN Artist AS ar ON ar.ArtistId = al.ArtistId
GROUP BY ar.ArtistId, ar.Name
ORDER BY revenue DESC
LIMIT 10;


/* ---------------------------------------------------------------------
   Q8. What are the best-selling tracks?
   Techniques: INNER JOIN (4 tables), GROUP BY, ORDER BY + LIMIT (top N)
   Note: many tracks sell the same number of units, so ties are broken
         by revenue and then by track name.
   --------------------------------------------------------------------- */
SELECT
    t.TrackId,
    t.Name                                     AS track,
    ar.Name                                    AS artist,
    SUM(il.Quantity)                           AS units_sold,
    ROUND(SUM(il.UnitPrice * il.Quantity), 2)  AS revenue
FROM InvoiceLine AS il
INNER JOIN Track  AS t  ON t.TrackId   = il.TrackId
INNER JOIN Album  AS al ON al.AlbumId  = t.AlbumId
INNER JOIN Artist AS ar ON ar.ArtistId = al.ArtistId
GROUP BY t.TrackId, t.Name, ar.Name
ORDER BY units_sold DESC, revenue DESC, track
LIMIT 10;


/* ---------------------------------------------------------------------
   Q9. Which tracks have never sold a single copy?
   Techniques: LEFT JOIN anti-join (IS NULL), ORDER BY
   --------------------------------------------------------------------- */
SELECT
    t.TrackId,
    t.Name AS track,
    g.Name AS genre
FROM Track AS t
LEFT JOIN InvoiceLine AS il
    ON il.TrackId = t.TrackId
LEFT JOIN Genre AS g
    ON g.GenreId = t.GenreId
WHERE il.InvoiceLineId IS NULL
ORDER BY genre, track;


/* ---------------------------------------------------------------------
   Q10. How do the sales reps compare on customer revenue?
   Techniques: LEFT JOIN, SELF JOIN (employee to manager), aggregates,
               GROUP BY
   Note: LEFT JOINs keep employees with no customers, shown with 0.
   --------------------------------------------------------------------- */
SELECT
    e.EmployeeId,
    e.FirstName || ' ' || e.LastName     AS employee,
    e.Title,
    m.FirstName || ' ' || m.LastName     AS reports_to,
    COUNT(DISTINCT c.CustomerId)         AS customers,
    ROUND(COALESCE(SUM(i.Total), 0), 2)  AS revenue_managed
FROM Employee AS e
LEFT JOIN Employee AS m
    ON m.EmployeeId = e.ReportsTo
LEFT JOIN Customer AS c
    ON c.SupportRepId = e.EmployeeId
LEFT JOIN Invoice AS i
    ON i.CustomerId = c.CustomerId
GROUP BY e.EmployeeId, employee, e.Title, reports_to
ORDER BY revenue_managed DESC;

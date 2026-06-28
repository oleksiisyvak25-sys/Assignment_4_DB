SET search_path TO library;


DROP TABLE IF EXISTS fines CASCADE;
DROP TABLE IF EXISTS loans CASCADE;
DROP TABLE IF EXISTS book_copies CASCADE;
DROP TABLE IF EXISTS book_authors CASCADE;
DROP TABLE IF EXISTS books CASCADE;
DROP TABLE IF EXISTS authors CASCADE;
DROP TABLE IF EXISTS categories CASCADE;
DROP TABLE IF EXISTS accounts CASCADE;
DROP TABLE IF EXISTS members CASCADE;
DROP TABLE IF EXISTS membership_types CASCADE;
DROP TABLE IF EXISTS librarians CASCADE;

CREATE TABLE membership_types (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL UNIQUE,
    max_loans INT NOT NULL DEFAULT 5  CHECK (max_loans > 0),
    loan_days INT NOT NULL DEFAULT 14 CHECK (loan_days > 0)
);

CREATE TABLE members (
    id SERIAL PRIMARY KEY,
    full_name VARCHAR(100) NOT NULL,
    email VARCHAR(200) NOT NULL UNIQUE,
    phone VARCHAR(20),
    registered_at TIMESTAMP NOT NULL DEFAULT NOW(),
    membership_type_id INT NOT NULL REFERENCES membership_types(id),
    active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE accounts (
    id SERIAL PRIMARY KEY,
    member_id INT NOT NULL UNIQUE REFERENCES members(id) ON DELETE CASCADE,
    username VARCHAR(100) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE librarians (
    id SERIAL PRIMARY KEY,
    full_name VARCHAR(100) NOT NULL,
    email VARCHAR(200) NOT NULL UNIQUE,
    hired_at DATE NOT NULL DEFAULT CURRENT_DATE,
    active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE categories (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL UNIQUE
);

CREATE TABLE books (
    id SERIAL PRIMARY KEY,
    isbn VARCHAR(20) UNIQUE,
    title VARCHAR(300) NOT NULL,
    category_id INT REFERENCES categories(id) ON DELETE SET NULL,
    publisher VARCHAR(200),
    year INT CHECK (year BETWEEN 1000 AND 2100),
    language VARCHAR(50) NOT NULL DEFAULT 'Ukrainian'
);

CREATE TABLE authors (
id SERIAL PRIMARY KEY,
full_name VARCHAR(200) NOT NULL,
birth_year INT CHECK (birth_year > 0),
nationality VARCHAR(100)
);

CREATE TABLE book_authors (
    book_id INT NOT NULL REFERENCES books(id)   ON DELETE CASCADE,
    author_id INT NOT NULL REFERENCES authors(id) ON DELETE CASCADE,
    PRIMARY KEY (book_id, author_id)
);

CREATE TABLE book_copies (
    id SERIAL PRIMARY KEY,
    book_id INT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
    condition VARCHAR(20) NOT NULL DEFAULT 'Good'
     CHECK (condition IN ('New', 'Good', 'Fair', 'Poor', 'Lost')),
    available BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE loans (
    id SERIAL PRIMARY KEY,
    copy_id INT NOT NULL REFERENCES book_copies(id),
    member_id INT NOT NULL REFERENCES members(id),
    librarian_id INT NOT NULL REFERENCES librarians(id),
    loaned_at TIMESTAMP NOT NULL DEFAULT NOW(),
    due_at TIMESTAMP NOT NULL,
    returned_at TIMESTAMP,
    CONSTRAINT due_after_loan CHECK (due_at > loaned_at)
);

CREATE TABLE fines (
    id SERIAL PRIMARY KEY,
    loan_id INT NOT NULL UNIQUE REFERENCES loans(id) ON DELETE CASCADE,
    amount NUMERIC(8,2) NOT NULL CHECK (amount > 0),
    issued_at TIMESTAMP NOT NULL DEFAULT NOW(),
    paid BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE INDEX idx_loans_member_id ON loans(member_id);
CREATE INDEX idx_loans_copy_id ON loans(copy_id);
CREATE INDEX idx_loans_due_at ON loans(due_at);
CREATE INDEX idx_books_category_id ON books(category_id);
CREATE INDEX idx_book_copies_book_id ON book_copies(book_id);
CREATE INDEX idx_fines_paid ON fines(paid);

SELECT * FROM membership_types;
SELECT * FROM members;
SELECT * FROM accounts;
SELECT * FROM librarians;
SELECT * FROM categories;
SELECT * FROM books;
SELECT * FROM authors;
SELECT * FROM book_authors;
SELECT * FROM book_copies;
SELECT * FROM loans;
SELECT * FROM fines;


CREATE OR REPLACE VIEW library.vw_catalog AS
SELECT 
    b.id AS book_id,
    b.title AS book_title,
    b.isbn,
    b.year AS publication_year,
    b.language,
    c.name AS category_name,
    STRING_AGG(a.full_name, ', ') AS authors_list,
    COUNT(bc.id) AS total_copies,
    COUNT(CASE WHEN bc.available = TRUE AND bc.condition != 'Lost' THEN 1 END) AS available_copies
FROM library.books b
LEFT JOIN library.categories c ON b.category_id = c.id
LEFT JOIN library.book_authors ba ON b.id = ba.book_id
LEFT JOIN library.authors a ON ba.author_id = a.id
LEFT JOIN library.book_copies bc ON b.id = bc.book_id
GROUP BY b.id, b.title, b.isbn, b.year, b.language, c.name;

GRANT SELECT ON library.vw_catalog TO lib_staff, lib_reader;

CREATE OR REPLACE PROCEDURE library.issue_book(
    p_copy_id INT,
    p_member_id INT,
    p_librarian_id INT,
    p_loan_days INT
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM library.book_copies WHERE id = p_copy_id AND available = TRUE) THEN
        RAISE EXCEPTION 'Error: The copy of the book with ID % is currently unavailable.', p_copy_id;
    END IF;

    INSERT INTO library.loans (copy_id, member_id, librarian_id, loaned_at, due_at)
    VALUES (p_copy_id, p_member_id, p_librarian_id, NOW(), NOW() + (p_loan_days || ' days')::INTERVAL);

    UPDATE library.book_copies
    SET available = FALSE
    WHERE id = p_copy_id;

    COMMIT;
END;
$$;

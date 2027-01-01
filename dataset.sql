

BEGIN;


-- 1. Subjects: the cards on the "Choose a Subject" page
CREATE TABLE subjects (
    subject_id    INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    subject_name  TEXT NOT NULL UNIQUE,
    rack          TEXT NOT NULL              -- rack letter in the library
);

-- 2. Students (and the librarian): login details and interests
CREATE TABLE students (
    student_id     INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name           TEXT NOT NULL,
    email          TEXT NOT NULL UNIQUE,
    password_hash  TEXT NOT NULL,            -- never store a plain password
    role           TEXT NOT NULL DEFAULT 'student'
                   CHECK (role IN ('student', 'librarian')),
    course         TEXT,
    interests      TEXT                      -- used by the AI recommender
);

-- 3. Books: details, cover photo and how many copies exist
CREATE TABLE books (
    book_id           INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title             TEXT NOT NULL,
    author            TEXT NOT NULL,
    subject_id        INTEGER NOT NULL REFERENCES subjects(subject_id),
    description       TEXT,                  -- used by the AI recommender
    shelf_location    TEXT,                  -- e.g. Rack A1 - Shelf 2
    cover_image       TEXT,                  -- file inside the static folder
    total_copies      INTEGER NOT NULL DEFAULT 1 CHECK (total_copies >= 0),
    available_copies  INTEGER NOT NULL DEFAULT 1,   -- copies on the shelf now
    copies_on_order   INTEGER NOT NULL DEFAULT 0 CHECK (copies_on_order >= 0),
    is_featured       INTEGER NOT NULL DEFAULT 0 CHECK (is_featured IN (0, 1)),
    UNIQUE (title, author),
    CHECK (available_copies >= 0 AND available_copies <= total_copies)
);

-- 4. Issues: who borrowed which book (return_date is empty until returned)
CREATE TABLE issues (
    issue_id     INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    book_id      INTEGER NOT NULL REFERENCES books(book_id),
    student_id   INTEGER NOT NULL REFERENCES students(student_id),
    issue_date   DATE NOT NULL DEFAULT CURRENT_DATE,
    due_date     DATE NOT NULL DEFAULT (CURRENT_DATE + 14),
    return_date  DATE
);

-- 5. Requests: students asking the library to buy a new book
CREATE TABLE requests (
    request_id    INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    student_id    INTEGER NOT NULL REFERENCES students(student_id),
    title         TEXT NOT NULL,
    subject_id    INTEGER REFERENCES subjects(subject_id),
    status        TEXT NOT NULL DEFAULT 'Pending Review'
                  CHECK (status IN ('Pending Review', 'Approved', 'Rejected')),
    requested_on  DATE NOT NULL DEFAULT CURRENT_DATE
);

CREATE INDEX idx_books_subject   ON books(subject_id);
CREATE INDEX idx_issues_book     ON issues(book_id);
CREATE INDEX idx_issues_student  ON issues(student_id);
CREATE INDEX idx_requests_status ON requests(status);

-- Automatic stock update: adding a row to "issues" takes one copy off the
-- shelf; filling in return_date puts it back. (A book with 0 copies cannot be issued.)
CREATE FUNCTION fn_issue_book() RETURNS trigger AS $$
BEGIN
    IF NEW.return_date IS NULL THEN
        UPDATE books SET available_copies = available_copies - 1
        WHERE book_id = NEW.book_id AND available_copies > 0;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'No available copies for book_id %', NEW.book_id;
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_issue_book AFTER INSERT ON issues
FOR EACH ROW EXECUTE FUNCTION fn_issue_book();

CREATE FUNCTION fn_return_book() RETURNS trigger AS $$
BEGIN
    UPDATE books SET available_copies = available_copies + 1
    WHERE book_id = NEW.book_id AND available_copies < total_copies;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_return_book AFTER UPDATE OF return_date ON issues
FOR EACH ROW
WHEN (OLD.return_date IS NULL AND NEW.return_date IS NOT NULL)
EXECUTE FUNCTION fn_return_book();

-- Ready-made views for the pages
CREATE VIEW v_book_stock AS
SELECT b.book_id, b.title, b.author, s.subject_name, b.shelf_location, b.cover_image,
       b.total_copies,
       b.available_copies,
       b.total_copies - b.available_copies AS issued_copies,
       b.copies_on_order,
       b.is_featured,
       CASE WHEN b.available_copies > 0 THEN 'Available' ELSE 'All copies issued' END AS status
FROM books b JOIN subjects s ON s.subject_id = b.subject_id;

CREATE VIEW v_subject_demand AS
SELECT s.subject_name,
       (SELECT COUNT(*) FROM requests r WHERE r.subject_id = s.subject_id) AS requests,
       (SELECT COUNT(*) FROM issues i JOIN books b ON b.book_id = i.book_id
         WHERE b.subject_id = s.subject_id) AS times_borrowed
FROM subjects s;


-- Subjects: exactly the 10 categories used by the website
INSERT INTO subjects (subject_name, rack) VALUES
  ('Java', 'A'),
  ('Python', 'B'),
  ('DBMS', 'C'),
  ('Computer Networking', 'D'),
  ('Web Design', 'E'),
  ('C Programming', 'F'),
  ('Operating Systems', 'G'),
  ('Data Structures', 'H'),
  ('Machine Learning', 'I'),
  ('Software Engineering', 'J');

INSERT INTO books (title, author, subject_id, description, shelf_location, cover_image,
                   total_copies, available_copies, copies_on_order, is_featured) VALUES
  ('Head First Java', 'Kathy Sierra, Bert Bates', 1, 'A visual, beginner-friendly introduction to Java, object-oriented programming, classes, objects and inheritance.', 'Rack A1 - Shelf 2', 'covers/java_1.png', 5, 4, 0, 1),
  ('Java: The Complete Reference', 'Herbert Schildt', 1, 'A complete guide to the Java language and its libraries, from basic syntax to collections, multithreading and networking.', 'Rack A1 - Shelf 1', 'covers/java_2.png', 8, 8, 0, 0),
  ('Effective Java', 'Joshua Bloch', 1, 'Best practices for writing clear, correct and efficient Java code, organised as practical items for experienced programmers.', 'Rack A2 - Shelf 1', 'covers/java_3.png', 10, 2, 0, 0),
  ('Core Java', 'Cay S. Horstmann', 1, 'A thorough tutorial and reference on Java covering fundamentals, generics, collections, concurrency and GUI programming.', 'Rack A2 - Shelf 1', 'covers/java_4.png', 5, 1, 0, 0),
  ('Java: A Beginner''s Guide', 'Herbert Schildt', 1, 'Step-by-step lessons for new programmers covering Java syntax, classes, exceptions and multithreading.', 'Rack A3 - Shelf 1', 'covers/java_5.png', 6, 5, 0, 0),
  ('Thinking in Java', 'Bruce Eckel', 1, 'A detailed look at how Java works and why, explaining object-oriented design, exceptions, collections and concurrency.', 'Rack A3 - Shelf 2', 'covers/java_6.png', 3, 2, 0, 0),
  ('Java Concurrency in Practice', 'Brian Goetz, Tim Peierls, Joshua Bloch, Joseph Bowbeer, David Holmes, Doug Lea', 1, 'A guide to writing correct concurrent Java programs, covering threads, synchronisation, thread pools and the Java memory model.', 'Rack A4 - Shelf 1', 'covers/java_7.png', 3, 3, 0, 0),
  ('Head First Design Patterns', 'Eric Freeman, Elisabeth Robson, Bert Bates, Kathy Sierra', 1, 'A visual introduction to object-oriented design patterns, with examples in Java.', 'Rack A4 - Shelf 1', 'covers/java_8.png', 6, 3, 0, 0),
  ('Programming with Java: A Primer', 'E. Balagurusamy', 1, 'A student-friendly textbook covering Java fundamentals, classes, inheritance, interfaces, exceptions and multithreading.', 'Rack A5 - Shelf 1', 'covers/java_9.png', 10, 1, 0, 0),
  ('Modern Java in Action', 'Raoul-Gabriel Urma, Mario Fusco, Alan Mycroft', 1, 'Explains lambdas, streams and other modern Java features for writing concise, functional-style code.', 'Rack A5 - Shelf 3', 'covers/java_10.png', 4, 4, 0, 0),
  ('Java Performance: The Definitive Guide', 'Scott Oaks', 1, 'Explains how to measure and tune the performance of Java applications, including the JVM, garbage collection and the JIT compiler.', 'Rack A6 - Shelf 1', 'covers/java_11.png', 6, 3, 0, 0),
  ('Java Generics and Collections', 'Maurice Naftalin, Philip Wadler', 1, 'A detailed guide to Java generics and the collections framework and how to use them effectively.', 'Rack A6 - Shelf 3', 'covers/java_12.png', 4, 4, 0, 0),
  ('Java in a Nutshell', 'Benjamin J. Evans, David Flanagan', 1, 'A quick reference to the Java language and its core libraries for working programmers.', 'Rack A7 - Shelf 2', 'covers/java_13.png', 10, 8, 0, 0),
  ('Introduction to Java Programming', 'Y. Daniel Liang', 1, 'A university textbook teaching programming fundamentals with Java, from basic syntax to data structures and GUI.', 'Rack A7 - Shelf 3', 'covers/java_14.png', 5, 4, 0, 0),
  ('Java: How to Program', 'Paul Deitel, Harvey Deitel', 1, 'A widely used textbook teaching Java with many complete programs, covering objects, collections, streams and concurrency.', 'Rack A8 - Shelf 2', 'covers/java_15.png', 3, 1, 0, 0),
  ('Head First Servlets and JSP', 'Bryan Basham, Kathy Sierra, Bert Bates', 1, 'A visual guide to building Java web applications with servlets and JavaServer Pages.', 'Rack A8 - Shelf 1', 'covers/java_16.png', 6, 1, 0, 0),
  ('Spring in Action', 'Craig Walls', 1, 'A guide to building Java applications with the Spring framework, including web apps, data access and configuration.', 'Rack A9 - Shelf 3', 'covers/java_17.png', 3, 0, 2, 0),
  ('Learning Java', 'Patrick Niemeyer, Daniel Leuck', 1, 'A practical introduction to the Java language and platform, covering core APIs, threads and networking.', 'Rack A9 - Shelf 2', 'covers/java_18.png', 8, 5, 0, 0),
  ('Java Network Programming', 'Elliotte Rusty Harold', 1, 'Shows how to write networked Java programs using sockets, URLs, HTTP and non-blocking I/O.', 'Rack A10 - Shelf 3', 'covers/java_19.png', 3, 1, 0, 0),
  ('Data Structures and Algorithms in Java', 'Robert Lafore', 1, 'An easy-to-follow introduction to data structures such as lists, stacks, trees and graphs, with Java code.', 'Rack A10 - Shelf 1', 'covers/java_20.png', 3, 1, 0, 0),
  ('Python Crash Course', 'Eric Matthes', 2, 'A hands-on introduction to Python programming with projects such as a game, data visualisations and a web app.', 'Rack B1 - Shelf 2', 'covers/python_1.png', 6, 5, 0, 1),
  ('Learning Python', 'Mark Lutz', 2, 'A comprehensive guide to the Python language covering types, functions, modules, classes and exceptions in depth.', 'Rack B1 - Shelf 2', 'covers/python_2.png', 8, 2, 0, 0),
  ('Automate the Boring Stuff with Python', 'Al Sweigart', 2, 'Practical Python for beginners: automate tasks such as working with files, spreadsheets, PDFs, web scraping and email.', 'Rack B2 - Shelf 2', 'covers/python_3.png', 5, 1, 0, 0),
  ('Fluent Python', 'Luciano Ramalho', 2, 'An in-depth guide to writing idiomatic Python, covering the data model, functions as objects, decorators, iterators and concurrency.', 'Rack B2 - Shelf 1', 'covers/python_4.png', 5, 3, 0, 0),
  ('Python Cookbook', 'David Beazley, Brian K. Jones', 2, 'A collection of practical recipes for common Python problems in data handling, files, functions, classes and concurrency.', 'Rack B3 - Shelf 3', 'covers/python_5.png', 10, 8, 0, 0),
  ('Think Python', 'Allen B. Downey', 2, 'A gentle introduction to programming and computer science using Python, with clear explanations and exercises.', 'Rack B3 - Shelf 1', 'covers/python_6.png', 10, 7, 0, 0),
  ('Python for Everybody', 'Charles R. Severance', 2, 'An introductory Python book for beginners covering variables, loops, files, data structures, web data and databases.', 'Rack B4 - Shelf 3', 'covers/python_7.png', 6, 4, 0, 0),
  ('Introducing Python', 'Bill Lubanovic', 2, 'A beginner-to-intermediate guide to Python covering syntax, data types, functions, modules, files and the web.', 'Rack B4 - Shelf 3', 'covers/python_8.png', 5, 3, 0, 0),
  ('Effective Python', 'Brett Slatkin', 2, 'Practical tips for writing better Python, organised as short items on syntax, functions, classes and concurrency.', 'Rack B5 - Shelf 3', 'covers/python_9.png', 5, 3, 0, 0),
  ('Python for Data Analysis', 'Wes McKinney', 2, 'A guide to data wrangling in Python using pandas and NumPy, including cleaning, grouping and time series.', 'Rack B5 - Shelf 3', 'covers/python_10.png', 3, 3, 0, 0),
  ('Python Tricks', 'Dan Bader', 2, 'A collection of tips and idioms that show how to write cleaner, more Pythonic code.', 'Rack B6 - Shelf 2', 'covers/python_11.png', 5, 4, 0, 0),
  ('Programming Python', 'Mark Lutz', 2, 'An in-depth tour of applying Python to real tasks such as GUIs, system tools, databases and internet scripting.', 'Rack B6 - Shelf 2', 'covers/python_12.png', 4, 1, 0, 0),
  ('Head First Python', 'Paul Barry', 2, 'A visual, hands-on introduction to Python with exercises on data, web apps and databases.', 'Rack B7 - Shelf 1', 'covers/python_13.png', 3, 1, 0, 0),
  ('Python Programming: An Introduction to Computer Science', 'John Zelle', 2, 'A beginner''s computer science textbook that teaches programming concepts and problem solving using Python.', 'Rack B7 - Shelf 3', 'covers/python_14.png', 10, 2, 0, 0),
  ('Learn Python the Hard Way', 'Zed A. Shaw', 2, 'A practice-based course where beginners learn Python by typing and running many short exercises.', 'Rack B8 - Shelf 2', 'covers/python_15.png', 10, 5, 0, 0),
  ('Python Data Science Handbook', 'Jake VanderPlas', 2, 'Covers the core Python data science tools: IPython, NumPy, pandas, Matplotlib and scikit-learn.', 'Rack B8 - Shelf 3', 'covers/python_16.png', 8, 3, 0, 0),
  ('Flask Web Development', 'Miguel Grinberg', 2, 'A hands-on guide to building web applications with the Flask framework, including templates, forms and databases.', 'Rack B9 - Shelf 2', 'covers/python_17.png', 5, 1, 0, 0),
  ('Django for Beginners', 'William S. Vincent', 2, 'Teaches web development with Django by building several complete projects step by step.', 'Rack B9 - Shelf 2', 'covers/python_18.png', 3, 3, 0, 0),
  ('Invent Your Own Computer Games with Python', 'Al Sweigart', 2, 'Teaches programming to beginners by building simple games in Python.', 'Rack B10 - Shelf 1', 'covers/python_19.png', 5, 5, 0, 0),
  ('Data Science from Scratch', 'Joel Grus', 2, 'Builds data science tools and algorithms from first principles in Python, including statistics and machine learning.', 'Rack B10 - Shelf 3', 'covers/python_20.png', 8, 4, 0, 0),
  ('Database System Concepts', 'Abraham Silberschatz, Henry F. Korth, S. Sudarshan', 3, 'A standard textbook on database systems covering the relational model, SQL, database design, transactions and storage.', 'Rack C1 - Shelf 2', 'covers/dbms_1.png', 6, 1, 0, 1),
  ('Fundamentals of Database Systems', 'Ramez Elmasri, Shamkant B. Navathe', 3, 'Covers relational databases, SQL, ER modelling, normalisation, indexing, query processing and transaction management.', 'Rack C1 - Shelf 3', 'covers/dbms_2.png', 5, 2, 0, 0),
  ('Database Management Systems', 'Raghu Ramakrishnan, Johannes Gehrke', 3, 'A textbook on database design and implementation including the relational model, SQL, storage, query evaluation and concurrency control.', 'Rack C2 - Shelf 2', 'covers/dbms_3.png', 5, 5, 0, 0),
  ('An Introduction to Database Systems', 'C. J. Date', 3, 'A rigorous introduction to database theory, focusing on the relational model and its foundations.', 'Rack C2 - Shelf 3', 'covers/dbms_4.png', 5, 4, 0, 0),
  ('Learning SQL', 'Alan Beaulieu', 3, 'A practical introduction to SQL: querying, filtering, joins, grouping, subqueries and data modification.', 'Rack C3 - Shelf 1', 'covers/dbms_5.png', 3, 2, 0, 0),
  ('Database Design for Mere Mortals', 'Michael J. Hernandez', 3, 'A plain-language guide to designing relational databases, from requirements and tables to keys and relationships.', 'Rack C3 - Shelf 1', 'covers/dbms_6.png', 4, 2, 0, 0),
  ('SQL Cookbook', 'Anthony Molinaro', 3, 'A collection of practical SQL recipes for querying, joining, reporting and working with data.', 'Rack C4 - Shelf 2', 'covers/dbms_7.png', 8, 5, 0, 0),
  ('Database Systems: The Complete Book', 'Hector Garcia-Molina, Jeffrey D. Ullman, Jennifer Widom', 3, 'A comprehensive textbook on database design, query languages, implementation and transaction processing.', 'Rack C4 - Shelf 1', 'covers/dbms_8.png', 5, 2, 0, 0),
  ('Designing Data-Intensive Applications', 'Martin Kleppmann', 3, 'Explores how modern data systems work, covering storage, replication, partitioning, transactions and distributed processing.', 'Rack C5 - Shelf 2', 'covers/dbms_9.png', 4, 1, 0, 0),
  ('Sams Teach Yourself SQL in 10 Minutes', 'Ben Forta', 3, 'Short lessons on essential SQL, including selecting and filtering data, joins, and inserting, updating and deleting records.', 'Rack C5 - Shelf 1', 'covers/dbms_10.png', 6, 4, 0, 0),
  ('SQL Antipatterns', 'Bill Karwin', 3, 'Describes common mistakes in database design and SQL queries and shows how to avoid them.', 'Rack C6 - Shelf 3', 'covers/dbms_11.png', 10, 4, 0, 0),
  ('High Performance MySQL', 'Baron Schwartz, Peter Zaitsev, Vadim Tkachenko', 3, 'Covers MySQL schema design, indexing, query optimisation, replication and scaling.', 'Rack C6 - Shelf 2', 'covers/dbms_12.png', 5, 2, 0, 0),
  ('Database Internals', 'Alex Petrov', 3, 'Explains how databases store data, build indexes and handle distributed systems and consensus.', 'Rack C7 - Shelf 1', 'covers/dbms_13.png', 8, 2, 0, 0),
  ('Seven Databases in Seven Weeks', 'Eric Redmond, Jim R. Wilson', 3, 'A guided tour of relational and NoSQL databases, comparing how each stores and queries data.', 'Rack C7 - Shelf 1', 'covers/dbms_14.png', 4, 4, 3, 0),
  ('MongoDB: The Definitive Guide', 'Shannon Bradshaw, Kristina Chodorow', 3, 'A guide to the MongoDB document database covering queries, indexing, aggregation and administration.', 'Rack C8 - Shelf 3', 'covers/dbms_15.png', 4, 3, 0, 0),
  ('PostgreSQL: Up and Running', 'Regina O. Obe, Leo S. Hsu', 3, 'A practical introduction to PostgreSQL features, administration and advanced SQL.', 'Rack C8 - Shelf 2', 'covers/dbms_16.png', 4, 4, 0, 0),
  ('SQL Performance Explained', 'Markus Winand', 3, 'Explains how indexes work and how to write SQL that runs fast on relational databases.', 'Rack C9 - Shelf 1', 'covers/dbms_17.png', 10, 1, 0, 0),
  ('Modern Database Management', 'Jeffrey A. Hoffer, Ramesh Venkataraman, Heikki Topi', 3, 'A textbook on database analysis, design and management, including modelling, SQL and administration.', 'Rack C9 - Shelf 1', 'covers/dbms_18.png', 5, 3, 0, 0),
  ('A First Course in Database Systems', 'Jeffrey D. Ullman, Jennifer Widom', 3, 'An introduction to database design, relational algebra, SQL and database programming.', 'Rack C10 - Shelf 3', 'covers/dbms_19.png', 4, 1, 0, 0),
  ('Relational Database Design and Implementation', 'Jan L. Harrington', 3, 'Explains how to design relational databases, from ER modelling and normalisation to implementation.', 'Rack C10 - Shelf 3', 'covers/dbms_20.png', 5, 1, 0, 0),
  ('Computer Networks', 'Andrew S. Tanenbaum, David J. Wetherall', 4, 'A classic networking textbook explaining the layers of the network stack, from physical links to protocols, the internet and applications.', 'Rack D1 - Shelf 3', 'covers/networking_1.png', 5, 4, 0, 1),
  ('Data Communications and Networking', 'Behrouz A. Forouzan', 4, 'Explains data communication, network models, protocols, addressing and network security with many diagrams.', 'Rack D1 - Shelf 3', 'covers/networking_2.png', 10, 2, 2, 0),
  ('Computer Networking: A Top-Down Approach', 'James F. Kurose, Keith W. Ross', 4, 'Teaches networking from the application layer down, covering HTTP, DNS, TCP, IP, routing and wireless networks.', 'Rack D2 - Shelf 2', 'covers/networking_3.png', 8, 8, 0, 0),
  ('TCP/IP Illustrated', 'W. Richard Stevens', 4, 'An in-depth look at how the TCP/IP protocol suite works, illustrated with packet traces and real examples.', 'Rack D2 - Shelf 2', 'covers/networking_4.png', 10, 2, 0, 0),
  ('Data and Computer Communications', 'William Stallings', 4, 'Covers data transmission, networking technologies, internet protocols and network security fundamentals.', 'Rack D3 - Shelf 2', 'covers/networking_5.png', 5, 2, 0, 0),
  ('TCP/IP Protocol Suite', 'Behrouz A. Forouzan', 4, 'A clear, visual explanation of the TCP/IP protocols, IP addressing, routing, and transport and application layer protocols.', 'Rack D3 - Shelf 3', 'covers/networking_6.png', 3, 2, 0, 0),
  ('Computer Networks: A Systems Approach', 'Larry L. Peterson, Bruce S. Davie', 4, 'Explains networking by showing how protocols and network systems are designed and built.', 'Rack D4 - Shelf 1', 'covers/networking_7.png', 5, 5, 0, 0),
  ('CCNA 200-301 Official Cert Guide', 'Wendell Odom', 4, 'An exam guide for Cisco CCNA covering network fundamentals, IP connectivity, network access and security basics.', 'Rack D4 - Shelf 2', 'covers/networking_8.png', 3, 3, 0, 0),
  ('Network Warrior', 'Gary A. Donahue', 4, 'A practical guide to real-world network administration using switches, routers and common protocols.', 'Rack D5 - Shelf 2', 'covers/networking_9.png', 4, 4, 0, 0),
  ('Cryptography and Network Security', 'William Stallings', 4, 'Covers cryptographic algorithms, key exchange, authentication and network security applications.', 'Rack D5 - Shelf 1', 'covers/networking_10.png', 6, 6, 0, 0),
  ('Internetworking with TCP/IP, Volume 1', 'Douglas E. Comer', 4, 'A detailed textbook on the principles, protocols and architecture of the TCP/IP internet.', 'Rack D6 - Shelf 1', 'covers/networking_11.png', 3, 1, 0, 0),
  ('Computer Networks and Internets', 'Douglas E. Comer', 4, 'An introduction to networking and the internet, covering data transmission, LANs, WANs and protocols.', 'Rack D6 - Shelf 2', 'covers/networking_12.png', 6, 6, 0, 0),
  ('CompTIA Network+ Certification All-in-One Exam Guide', 'Mike Meyers', 4, 'An exam preparation guide covering network technologies, installation, troubleshooting and security.', 'Rack D7 - Shelf 1', 'covers/networking_13.png', 6, 6, 0, 0),
  ('Wireless Communications and Networks', 'William Stallings', 4, 'Covers wireless transmission, cellular systems, wireless LANs and mobile networking.', 'Rack D7 - Shelf 3', 'covers/networking_14.png', 10, 7, 0, 0),
  ('High Performance Browser Networking', 'Ilya Grigorik', 4, 'Explains how browsers use TCP, TLS, HTTP and WebSockets, and how to make web apps faster.', 'Rack D8 - Shelf 3', 'covers/networking_15.png', 5, 4, 0, 0),
  ('Network Security Essentials', 'William Stallings', 4, 'An introduction to network security covering cryptography, authentication, email, IP and web security.', 'Rack D8 - Shelf 3', 'covers/networking_16.png', 5, 3, 0, 0),
  ('Unix Network Programming', 'W. Richard Stevens', 4, 'A classic guide to writing networked programs using sockets and the UNIX network APIs.', 'Rack D9 - Shelf 1', 'covers/networking_17.png', 5, 2, 0, 0),
  ('Routing TCP/IP, Volume 1', 'Jeff Doyle, Jennifer DeHaven Carroll', 4, 'Explains IP routing and the routing protocols such as RIP, OSPF, IS-IS and BGP.', 'Rack D9 - Shelf 2', 'covers/networking_18.png', 3, 2, 0, 0),
  ('Practical Packet Analysis', 'Chris Sanders', 4, 'Shows how to capture and analyse network traffic with Wireshark to troubleshoot networks.', 'Rack D10 - Shelf 2', 'covers/networking_19.png', 5, 2, 0, 0),
  ('Networking All-in-One For Dummies', 'Doug Lowe', 4, 'A beginner-friendly overview of networking concepts, hardware, protocols and administration.', 'Rack D10 - Shelf 1', 'covers/networking_20.png', 3, 3, 0, 0),
  ('HTML and CSS: Design and Build Websites', 'Jon Duckett', 5, 'A visually rich beginner''s guide to writing HTML and CSS and building well-structured, good-looking web pages.', 'Rack E1 - Shelf 3', 'covers/webdesign_1.png', 8, 3, 0, 1),
  ('Head First HTML and CSS', 'Elisabeth Robson, Eric Freeman', 5, 'A friendly, picture-led introduction to HTML and CSS covering page structure, styling, layout and web fonts.', 'Rack E1 - Shelf 3', 'covers/webdesign_2.png', 5, 2, 0, 0),
  ('Learning Web Design', 'Jennifer Robbins', 5, 'A beginner''s guide to web design covering HTML, CSS, responsive layout, web graphics and JavaScript basics.', 'Rack E2 - Shelf 1', 'covers/webdesign_3.png', 4, 4, 0, 0),
  ('HTML5: The Missing Manual', 'Matthew MacDonald', 5, 'A practical guide to HTML5 features including semantic elements, forms, audio, video, canvas and offline web apps.', 'Rack E2 - Shelf 1', 'covers/webdesign_4.png', 6, 4, 0, 0),
  ('Don''t Make Me Think', 'Steve Krug', 5, 'A short, practical introduction to web usability and designing pages that users can understand at a glance.', 'Rack E3 - Shelf 3', 'covers/webdesign_5.png', 8, 8, 0, 0),
  ('JavaScript and jQuery: Interactive Front-End Web Development', 'Jon Duckett', 5, 'A visual guide to adding interactivity to web pages using JavaScript and jQuery.', 'Rack E3 - Shelf 3', 'covers/webdesign_6.png', 5, 5, 0, 0),
  ('CSS: The Definitive Guide', 'Eric A. Meyer, Estelle Weyl', 5, 'A thorough reference to CSS, including selectors, layout, flexbox, grid, colours and animations.', 'Rack E4 - Shelf 3', 'covers/webdesign_7.png', 10, 6, 0, 0),
  ('Responsive Web Design', 'Ethan Marcotte', 5, 'A short introduction to building flexible websites that adapt to different screen sizes.', 'Rack E4 - Shelf 2', 'covers/webdesign_8.png', 5, 4, 0, 0),
  ('Eloquent JavaScript', 'Marijn Haverbeke', 5, 'A modern introduction to JavaScript programming, covering language basics, the browser and Node.js.', 'Rack E5 - Shelf 3', 'covers/webdesign_9.png', 10, 7, 0, 0),
  ('Learning PHP, MySQL and JavaScript', 'Robin Nixon', 5, 'A beginner''s guide to building dynamic websites using PHP, MySQL, JavaScript, CSS and HTML5.', 'Rack E5 - Shelf 2', 'covers/webdesign_10.png', 6, 2, 0, 0),
  ('CSS Secrets', 'Lea Verou', 5, 'Shows clever, practical CSS techniques for backgrounds, shapes, effects, animation and layout.', 'Rack E6 - Shelf 3', 'covers/webdesign_11.png', 8, 5, 0, 0),
  ('You Don''t Know JS Yet', 'Kyle Simpson', 5, 'A deep look at how JavaScript works, covering scope, closures, types and the language''s core mechanisms.', 'Rack E6 - Shelf 1', 'covers/webdesign_12.png', 10, 7, 0, 0),
  ('JavaScript: The Good Parts', 'Douglas Crockford', 5, 'A short guide to the well-designed features of JavaScript and how to avoid the problem areas.', 'Rack E7 - Shelf 3', 'covers/webdesign_13.png', 10, 4, 0, 0),
  ('JavaScript: The Definitive Guide', 'David Flanagan', 5, 'A comprehensive reference to the JavaScript language and the web browser APIs.', 'Rack E7 - Shelf 1', 'covers/webdesign_14.png', 10, 7, 0, 0),
  ('The Design of Everyday Things', 'Don Norman', 5, 'Explains the principles of good design and usability that apply to products and interfaces.', 'Rack E8 - Shelf 2', 'covers/webdesign_15.png', 6, 3, 0, 0),
  ('Atomic Design', 'Brad Frost', 5, 'A method for building interface design systems from small reusable components.', 'Rack E8 - Shelf 1', 'covers/webdesign_16.png', 8, 8, 0, 0),
  ('Learning React', 'Alex Banks, Eve Porcello', 5, 'An introduction to building user interfaces with React, covering components, state and hooks.', 'Rack E9 - Shelf 2', 'covers/webdesign_17.png', 10, 6, 0, 0),
  ('CSS in Depth', 'Keith J. Grant', 5, 'Explains CSS layout, flexbox, grid, animation and how to structure maintainable stylesheets.', 'Rack E9 - Shelf 3', 'covers/webdesign_18.png', 5, 4, 0, 0),
  ('Refactoring UI', 'Adam Wathan, Steve Schoger', 5, 'Practical design tips for developers on layout, colour, typography and polishing interfaces.', 'Rack E10 - Shelf 2', 'covers/webdesign_19.png', 6, 4, 0, 0),
  ('HTML and CSS: The Complete Reference', 'Thomas A. Powell', 5, 'A complete reference covering HTML elements, attributes and CSS properties.', 'Rack E10 - Shelf 2', 'covers/webdesign_20.png', 10, 5, 0, 0),
  ('The C Programming Language', 'Brian W. Kernighan, Dennis M. Ritchie', 6, 'The classic concise reference to C by its creators, covering types, control flow, functions, pointers and input/output.', 'Rack F1 - Shelf 1', 'covers/c_1.png', 3, 3, 0, 1),
  ('Let Us C', 'Yashavant Kanetkar', 6, 'A popular beginner''s book for learning C programming with simple explanations, examples and exercises.', 'Rack F1 - Shelf 1', 'covers/c_2.png', 4, 1, 0, 0),
  ('Programming in ANSI C', 'E. Balagurusamy', 6, 'A student-friendly textbook covering ANSI C fundamentals, arrays, functions, pointers, structures and file handling.', 'Rack F2 - Shelf 2', 'covers/c_3.png', 5, 4, 0, 0),
  ('C Programming: A Modern Approach', 'K. N. King', 6, 'A thorough, modern introduction to C including pointers, strings, dynamic memory and the standard library.', 'Rack F2 - Shelf 1', 'covers/c_4.png', 6, 2, 0, 0),
  ('Programming in C', 'Stephen G. Kochan', 6, 'A clear tutorial on the C language covering data types, control statements, functions, pointers and the preprocessor.', 'Rack F3 - Shelf 3', 'covers/c_5.png', 5, 3, 0, 0),
  ('Head First C', 'David Griffiths, Dawn Griffiths', 6, 'A visual, hands-on guide to C focusing on memory, pointers, strings and threads.', 'Rack F3 - Shelf 1', 'covers/c_6.png', 3, 1, 0, 0),
  ('Expert C Programming: Deep C Secrets', 'Peter van der Linden', 6, 'An entertaining look at advanced C topics, pitfalls, pointers and how C programs work.', 'Rack F4 - Shelf 2', 'covers/c_7.png', 5, 4, 0, 0),
  ('C: The Complete Reference', 'Herbert Schildt', 6, 'A complete reference to the C language and its standard library, from basics to advanced topics.', 'Rack F4 - Shelf 3', 'covers/c_8.png', 4, 1, 0, 0),
  ('Understanding Pointers in C', 'Yashavant Kanetkar', 6, 'Focuses on pointers in C, explaining memory, arrays, strings, structures and dynamic allocation.', 'Rack F5 - Shelf 3', 'covers/c_9.png', 5, 5, 0, 0),
  ('Problem Solving and Program Design in C', 'Jeri R. Hanly, Elliot B. Koffman', 6, 'Teaches programming and problem solving in C with step-by-step design methods.', 'Rack F5 - Shelf 2', 'covers/c_10.png', 5, 2, 0, 0),
  ('C Interfaces and Implementations', 'David R. Hanson', 6, 'Shows how to design and build reusable C libraries through worked examples.', 'Rack F6 - Shelf 3', 'covers/c_11.png', 8, 7, 0, 0),
  ('21st Century C', 'Ben Klemens', 6, 'Modern C practices and tools, including build tools, debugging and useful libraries.', 'Rack F6 - Shelf 1', 'covers/c_12.png', 4, 3, 0, 0),
  ('Pointers on C', 'Kenneth A. Reek', 6, 'A thorough course in C with strong coverage of pointers, data structures and dynamic memory.', 'Rack F7 - Shelf 3', 'covers/c_13.png', 3, 3, 0, 0),
  ('C Primer Plus', 'Stephen Prata', 6, 'A beginner-friendly, comprehensive introduction to C with many examples and review questions.', 'Rack F7 - Shelf 3', 'covers/c_14.png', 5, 4, 0, 0),
  ('Modern C', 'Jens Gustedt', 6, 'A guide to the C language and its modern standards, focusing on writing correct and portable code.', 'Rack F8 - Shelf 2', 'covers/c_15.png', 10, 1, 0, 0),
  ('Algorithms in C', 'Robert Sedgewick', 6, 'Presents fundamental algorithms and data structures, such as sorting, searching and graphs, implemented in C.', 'Rack F8 - Shelf 1', 'covers/c_16.png', 8, 3, 0, 0),
  ('Mastering Algorithms with C', 'Kyle Loudon', 6, 'Explains practical data structures and algorithms with complete C implementations.', 'Rack F9 - Shelf 1', 'covers/c_17.png', 6, 2, 0, 0),
  ('C Programming Absolute Beginner''s Guide', 'Greg Perry, Dean Miller', 6, 'A simple, step-by-step introduction to programming in C for complete beginners.', 'Rack F9 - Shelf 3', 'covers/c_18.png', 3, 3, 0, 0),
  ('Test Your C Skills', 'Yashavant Kanetkar', 6, 'A collection of C questions and answers for practice, covering pointers, arrays, strings and more.', 'Rack F10 - Shelf 3', 'covers/c_19.png', 8, 7, 0, 0),
  ('The C Puzzle Book', 'Alan R. Feuer', 6, 'A set of C puzzles that test understanding of operators, expressions and program behaviour.', 'Rack F10 - Shelf 2', 'covers/c_20.png', 8, 6, 0, 0),
  ('Operating System Concepts', 'Abraham Silberschatz, Peter B. Galvin, Greg Gagne', 7, 'A standard OS textbook on processes, threads, scheduling, synchronisation, memory management and file systems.', 'Rack G1 - Shelf 1', 'covers/os_1.png', 10, 7, 0, 1),
  ('Modern Operating Systems', 'Andrew S. Tanenbaum, Herbert Bos', 7, 'Explains how operating systems work: processes, memory, file systems, input/output, security and virtualisation.', 'Rack G1 - Shelf 1', 'covers/os_2.png', 3, 2, 0, 0),
  ('Operating Systems: Internals and Design Principles', 'William Stallings', 7, 'Covers the design principles behind modern operating systems, including concurrency, scheduling, memory and file management.', 'Rack G2 - Shelf 1', 'covers/os_3.png', 5, 1, 0, 0),
  ('Operating Systems: Three Easy Pieces', 'Remzi H. Arpaci-Dusseau, Andrea C. Arpaci-Dusseau', 7, 'A readable introduction to operating systems organised around virtualisation, concurrency and persistence.', 'Rack G2 - Shelf 2', 'covers/os_4.png', 10, 1, 0, 0),
  ('Operating Systems: A Concept-Based Approach', 'D. M. Dhamdhere', 7, 'A textbook on operating system concepts including process management, memory management, file systems and security.', 'Rack G3 - Shelf 2', 'covers/os_5.png', 5, 1, 0, 0),
  ('The Linux Command Line', 'William E. Shotts Jr.', 7, 'A beginner''s guide to using the Linux shell, covering commands, files, scripting and everyday system tasks.', 'Rack G3 - Shelf 1', 'covers/os_6.png', 10, 8, 0, 0),
  ('Understanding the Linux Kernel', 'Daniel P. Bovet, Marco Cesati', 7, 'Explains how the Linux kernel works, including process management, memory management and file systems.', 'Rack G4 - Shelf 2', 'covers/os_7.png', 8, 3, 0, 0),
  ('Linux Kernel Development', 'Robert Love', 7, 'An introduction to the design and implementation of the Linux kernel.', 'Rack G4 - Shelf 3', 'covers/os_8.png', 8, 2, 0, 0),
  ('Advanced Programming in the UNIX Environment', 'W. Richard Stevens, Stephen A. Rago', 7, 'A guide to UNIX system programming covering files, processes, signals, threads and inter-process communication.', 'Rack G5 - Shelf 3', 'covers/os_9.png', 4, 3, 0, 0),
  ('Operating Systems', 'Harvey M. Deitel, Paul J. Deitel, David R. Choffnes', 7, 'A textbook covering operating system concepts, process and thread management, memory, file systems and security.', 'Rack G5 - Shelf 2', 'covers/os_10.png', 6, 6, 0, 0),
  ('Computer Systems: A Programmer''s Perspective', 'Randal E. Bryant, David R. O''Hallaron', 7, 'Explains how hardware, the operating system and programs interact, covering memory, linking, processes and networking.', 'Rack G6 - Shelf 3', 'covers/os_11.png', 10, 8, 0, 0),
  ('Operating Systems: Design and Implementation', 'Andrew S. Tanenbaum, Albert S. Woodhull', 7, 'Explains operating system design using the MINIX system as a worked example.', 'Rack G6 - Shelf 1', 'covers/os_12.png', 3, 3, 0, 0),
  ('UNIX Concepts and Applications', 'Sumitabha Das', 7, 'Explains UNIX commands, the file system, shell programming and system administration basics.', 'Rack G7 - Shelf 3', 'covers/os_13.png', 4, 1, 0, 0),
  ('How Linux Works', 'Brian Ward', 7, 'Describes how Linux works under the hood, including booting, devices, networking and the shell.', 'Rack G7 - Shelf 3', 'covers/os_14.png', 8, 7, 0, 0),
  ('The Design of the UNIX Operating System', 'Maurice J. Bach', 7, 'A classic description of the internal algorithms and data structures of the UNIX kernel.', 'Rack G8 - Shelf 3', 'covers/os_15.png', 3, 0, 4, 0),
  ('Linux Device Drivers', 'Jonathan Corbet, Alessandro Rubini, Greg Kroah-Hartman', 7, 'A guide to writing device drivers for the Linux kernel.', 'Rack G8 - Shelf 3', 'covers/os_16.png', 6, 2, 0, 0),
  ('Windows Internals', 'Pavel Yosifovich, Alex Ionescu, Mark E. Russinovich, David A. Solomon', 7, 'Explains the architecture of the Windows operating system, including processes, memory and security.', 'Rack G9 - Shelf 3', 'covers/os_17.png', 5, 5, 0, 0),
  ('Operating System Concepts Essentials', 'Abraham Silberschatz, Peter B. Galvin, Greg Gagne', 7, 'A shorter edition of the OS textbook covering the essential concepts of processes, memory and storage.', 'Rack G9 - Shelf 1', 'covers/os_18.png', 3, 3, 0, 0),
  ('UNIX Shell Programming', 'Yashavant Kanetkar', 7, 'A beginner-friendly guide to writing UNIX shell scripts and using common commands.', 'Rack G10 - Shelf 1', 'covers/os_19.png', 5, 5, 0, 0),
  ('Principles of Operating Systems', 'Brian L. Stuart', 7, 'An introduction to operating system principles using C and assembly to show how they work.', 'Rack G10 - Shelf 3', 'covers/os_20.png', 6, 3, 0, 0),
  ('Data Structures Using C', 'Reema Thareja', 8, 'Explains arrays, linked lists, stacks, queues, trees, graphs, sorting and searching with C programs.', 'Rack H1 - Shelf 2', 'covers/ds_1.png', 3, 3, 0, 1),
  ('Introduction to Algorithms', 'Thomas H. Cormen, Charles E. Leiserson, Ronald L. Rivest, Clifford Stein', 8, 'A comprehensive reference on algorithms and data structures including sorting, graphs, dynamic programming and analysis.', 'Rack H1 - Shelf 3', 'covers/ds_2.png', 5, 1, 0, 0),
  ('Data Structures and Algorithms Made Easy', 'Narasimha Karumanchi', 8, 'A problem-solving approach to data structures and algorithms, useful for exam and interview preparation.', 'Rack H2 - Shelf 1', 'covers/ds_3.png', 6, 2, 0, 0),
  ('Fundamentals of Data Structures in C', 'Ellis Horowitz, Sartaj Sahni, Susan Anderson-Freed', 8, 'A textbook introducing data structures in C, including lists, trees, graphs, hashing and sorting.', 'Rack H2 - Shelf 2', 'covers/ds_4.png', 8, 4, 0, 0),
  ('Data Structures and Algorithm Analysis in C', 'Mark Allen Weiss', 8, 'Covers data structures and the analysis of algorithms, including lists, trees, hashing, heaps, sorting and graphs.', 'Rack H3 - Shelf 2', 'covers/ds_5.png', 6, 2, 0, 0),
  ('Grokking Algorithms', 'Aditya Bhargava', 8, 'An illustrated, friendly introduction to algorithms such as binary search, sorting, graphs and dynamic programming.', 'Rack H3 - Shelf 3', 'covers/ds_6.png', 6, 5, 0, 0),
  ('Algorithms', 'Robert Sedgewick, Kevin Wayne', 8, 'A widely used text on fundamental algorithms and data structures with Java implementations.', 'Rack H4 - Shelf 3', 'covers/ds_7.png', 6, 4, 0, 0),
  ('The Algorithm Design Manual', 'Steven S. Skiena', 8, 'A practical guide to designing algorithms, with a catalogue of classic algorithmic problems.', 'Rack H4 - Shelf 1', 'covers/ds_8.png', 4, 1, 0, 0),
  ('Cracking the Coding Interview', 'Gayle Laakmann McDowell', 8, 'Interview preparation with programming questions on data structures and algorithms, along with solutions and tips.', 'Rack H5 - Shelf 2', 'covers/ds_9.png', 5, 5, 0, 0),
  ('Fundamentals of Computer Algorithms', 'Ellis Horowitz, Sartaj Sahni, Sanguthevar Rajasekaran', 8, 'Covers algorithm design techniques such as divide and conquer, greedy methods, dynamic programming and backtracking.', 'Rack H5 - Shelf 1', 'covers/ds_10.png', 5, 3, 0, 0),
  ('Data Structures and Algorithms in Python', 'Michael T. Goodrich, Roberto Tamassia, Michael H. Goldwasser', 8, 'Teaches data structures and algorithms with Python implementations and analysis.', 'Rack H6 - Shelf 2', 'covers/ds_11.png', 8, 5, 0, 0),
  ('Data Structures and Algorithms in C++', 'Michael T. Goodrich, Roberto Tamassia, David M. Mount', 8, 'Covers data structures and algorithms with C++ implementations and analysis.', 'Rack H6 - Shelf 3', 'covers/ds_12.png', 3, 3, 0, 0),
  ('Algorithm Design', 'Jon Kleinberg, Éva Tardos', 8, 'Teaches algorithm design techniques through problems, covering greedy methods, dynamic programming and network flow.', 'Rack H7 - Shelf 1', 'covers/ds_13.png', 5, 5, 0, 0),
  ('The Art of Computer Programming, Volume 1', 'Donald E. Knuth', 8, 'The classic work on fundamental algorithms, covering data structures and mathematical foundations.', 'Rack H7 - Shelf 1', 'covers/ds_14.png', 8, 3, 0, 0),
  ('Data Structures Through C in Depth', 'S. K. Srivastava, Deepali Srivastava', 8, 'A student textbook explaining data structures in C, with detailed programs.', 'Rack H8 - Shelf 2', 'covers/ds_15.png', 5, 4, 0, 0),
  ('Introduction to the Design and Analysis of Algorithms', 'Anany Levitin', 8, 'Teaches algorithm design strategies and analysis using clear examples and puzzles.', 'Rack H8 - Shelf 2', 'covers/ds_16.png', 4, 4, 0, 0),
  ('Programming Pearls', 'Jon Bentley', 8, 'Essays on programming problems, efficient algorithms and clever solutions.', 'Rack H9 - Shelf 3', 'covers/ds_17.png', 5, 4, 0, 0),
  ('Algorithms Unlocked', 'Thomas H. Cormen', 8, 'A short, non-technical introduction to how important algorithms work.', 'Rack H9 - Shelf 1', 'covers/ds_18.png', 10, 7, 0, 0),
  ('Data Structures: A Pseudocode Approach with C', 'Richard F. Gilberg, Behrouz A. Forouzan', 8, 'Explains data structures using pseudocode and then C, for first and second-year students.', 'Rack H10 - Shelf 3', 'covers/ds_19.png', 8, 2, 0, 0),
  ('Data Structures (Schaum''s Outline)', 'Seymour Lipschutz', 8, 'A study guide with solved problems on arrays, lists, stacks, queues, trees, graphs and sorting.', 'Rack H10 - Shelf 2', 'covers/ds_20.png', 5, 3, 0, 0),
  ('Software Engineering', 'Ian Sommerville', 10, 'A widely used textbook on software processes, requirements, design, testing, agile methods and project management.', 'Rack J1 - Shelf 3', 'covers/se_1.png', 3, 2, 0, 1),
  ('Software Engineering: A Practitioner''s Approach', 'Roger S. Pressman, Bruce R. Maxim', 10, 'Covers the software process, requirements, design, testing, quality assurance and project management.', 'Rack J1 - Shelf 3', 'covers/se_2.png', 5, 3, 0, 0),
  ('Fundamentals of Software Engineering', 'Rajib Mall', 10, 'Explains software life cycle models, requirements, design, coding, testing and maintenance for students.', 'Rack J2 - Shelf 3', 'covers/se_3.png', 4, 4, 0, 0),
  ('The Mythical Man-Month', 'Frederick P. Brooks Jr.', 10, 'Classic essays on managing large software projects, team size and why adding people to a late project makes it later.', 'Rack J2 - Shelf 1', 'covers/se_4.png', 8, 5, 0, 0),
  ('Clean Code', 'Robert C. Martin', 10, 'A guide to writing readable, maintainable code, covering naming, functions, comments, formatting and refactoring.', 'Rack J3 - Shelf 1', 'covers/se_5.png', 4, 2, 0, 0),
  ('Design Patterns', 'Erich Gamma, Richard Helm, Ralph Johnson, John Vlissides', 10, 'A catalogue of reusable object-oriented design patterns for solving common software design problems.', 'Rack J3 - Shelf 2', 'covers/se_6.png', 4, 3, 0, 0),
  ('The Pragmatic Programmer', 'Andrew Hunt, David Thomas', 10, 'Practical advice for software developers on craft, tools, design, testing and working effectively.', 'Rack J4 - Shelf 3', 'covers/se_7.png', 8, 4, 0, 0),
  ('Code Complete', 'Steve McConnell', 10, 'A comprehensive guide to software construction, covering design, coding practices, debugging and testing.', 'Rack J4 - Shelf 2', 'covers/se_8.png', 10, 7, 0, 0),
  ('Refactoring', 'Martin Fowler', 10, 'Describes how to improve the design of existing code safely through small, behaviour-preserving changes.', 'Rack J5 - Shelf 3', 'covers/se_9.png', 5, 1, 0, 0),
  ('Scrum: The Art of Doing Twice the Work in Half the Time', 'Jeff Sutherland', 10, 'An introduction to the Scrum framework for agile project management and teamwork.', 'Rack J5 - Shelf 2', 'covers/se_10.png', 4, 2, 4, 0),
  ('Clean Architecture', 'Robert C. Martin', 10, 'Explains principles for designing software structure so systems stay flexible and maintainable.', 'Rack J6 - Shelf 2', 'covers/se_11.png', 10, 0, 4, 0),
  ('Head First Software Development', 'Dan Pilone, Russ Miles', 10, 'A visual guide to software development practices, from requirements and iterations to testing.', 'Rack J6 - Shelf 1', 'covers/se_12.png', 3, 3, 0, 0),
  ('The Phoenix Project', 'Gene Kim, Kevin Behr, George Spafford', 10, 'A novel about IT operations and DevOps that illustrates how to improve software delivery.', 'Rack J7 - Shelf 3', 'covers/se_13.png', 8, 5, 0, 0),
  ('Continuous Delivery', 'Jez Humble, David Farley', 10, 'Describes how to release software reliably through automated building, testing and deployment.', 'Rack J7 - Shelf 2', 'covers/se_14.png', 5, 4, 0, 0),
  ('Software Engineering at Google', 'Titus Winters, Tom Manshreck, Hyrum Wright', 10, 'Describes the engineering practices, culture and tools used to build and maintain large-scale software.', 'Rack J8 - Shelf 3', 'covers/se_15.png', 3, 1, 0, 0),
  ('Test Driven Development: By Example', 'Kent Beck', 10, 'Teaches test-driven development through worked examples in small red-green-refactor steps.', 'Rack J8 - Shelf 3', 'covers/se_16.png', 5, 2, 0, 0),
  ('Domain-Driven Design', 'Eric Evans', 10, 'Presents an approach to designing complex software around a model of the business domain.', 'Rack J9 - Shelf 3', 'covers/se_17.png', 10, 4, 0, 0),
  ('Peopleware', 'Tom DeMarco, Timothy Lister', 10, 'A classic book on the human side of software projects, teams and productivity.', 'Rack J9 - Shelf 1', 'covers/se_18.png', 5, 4, 4, 0),
  ('UML Distilled', 'Martin Fowler', 10, 'A brief guide to the most useful parts of the Unified Modeling Language.', 'Rack J10 - Shelf 3', 'covers/se_19.png', 5, 4, 0, 0),
  ('Software Engineering', 'K. K. Aggarwal, Yogesh Singh', 10, 'A student textbook covering software life cycles, requirements, design, testing and maintenance.', 'Rack J10 - Shelf 2', 'covers/se_20.png', 8, 6, 0, 0),
  ('Hands-On Machine Learning with Scikit-Learn, Keras and TensorFlow', 'Aurélien Géron', 9, 'A practical guide to machine learning and deep learning, building models with Scikit-Learn, Keras and TensorFlow.', 'Rack I1 - Shelf 1', 'covers/ml_1.png', 5, 5, 0, 1),
  ('Machine Learning', 'Tom M. Mitchell', 9, 'A foundational textbook introducing learning algorithms such as decision trees, neural networks, Bayesian learning and reinforcement learning.', 'Rack I1 - Shelf 3', 'covers/ml_2.png', 3, 3, 0, 0),
  ('Pattern Recognition and Machine Learning', 'Christopher M. Bishop', 9, 'A graduate-level text on probabilistic machine learning, covering classification, regression, neural networks and graphical models.', 'Rack I2 - Shelf 2', 'covers/ml_3.png', 8, 4, 0, 0),
  ('The Hundred-Page Machine Learning Book', 'Andriy Burkov', 9, 'A short, concise overview of key machine learning ideas, algorithms and practical advice.', 'Rack I2 - Shelf 1', 'covers/ml_4.png', 4, 4, 0, 0),
  ('Introduction to Machine Learning with Python', 'Andreas C. Müller, Sarah Guido', 9, 'A practical introduction to building machine learning models in Python with scikit-learn.', 'Rack I3 - Shelf 3', 'covers/ml_5.png', 8, 2, 0, 0),
  ('Python Machine Learning', 'Sebastian Raschka', 9, 'Covers machine learning with Python, including classification, regression, clustering and neural networks.', 'Rack I3 - Shelf 3', 'covers/ml_6.png', 8, 4, 0, 0),
  ('Deep Learning with Python', 'François Chollet', 9, 'An introduction to deep learning using Python and Keras, written by the creator of Keras.', 'Rack I4 - Shelf 1', 'covers/ml_7.png', 4, 2, 0, 0),
  ('An Introduction to Statistical Learning', 'Gareth James, Daniela Witten, Trevor Hastie, Robert Tibshirani', 9, 'An accessible introduction to statistical learning methods such as regression, classification, trees and clustering.', 'Rack I4 - Shelf 1', 'covers/ml_8.png', 5, 4, 0, 0),
  ('The Elements of Statistical Learning', 'Trevor Hastie, Robert Tibshirani, Jerome Friedman', 9, 'An advanced text on statistical learning covering supervised and unsupervised methods.', 'Rack I5 - Shelf 1', 'covers/ml_9.png', 5, 2, 0, 0),
  ('Reinforcement Learning: An Introduction', 'Richard S. Sutton, Andrew G. Barto', 9, 'The standard introduction to reinforcement learning, covering value functions, policies and learning from interaction.', 'Rack I5 - Shelf 2', 'covers/ml_10.png', 5, 3, 0, 0),
  ('Machine Learning: A Probabilistic Perspective', 'Kevin P. Murphy', 9, 'A comprehensive textbook presenting machine learning through probability and statistics.', 'Rack I6 - Shelf 1', 'covers/ml_11.png', 6, 4, 0, 0),
  ('Machine Learning Yearning', 'Andrew Ng', 9, 'Practical advice on structuring machine learning projects and diagnosing problems.', 'Rack I6 - Shelf 1', 'covers/ml_12.png', 3, 2, 0, 0),
  ('Deep Learning with PyTorch', 'Eli Stevens, Luca Antiga, Thomas Viehmann', 9, 'A hands-on guide to building and training neural networks with PyTorch.', 'Rack I7 - Shelf 1', 'covers/ml_13.png', 5, 4, 0, 0),
  ('Designing Machine Learning Systems', 'Chip Huyen', 9, 'Explains how to design, deploy and maintain machine learning systems in production.', 'Rack I7 - Shelf 1', 'covers/ml_14.png', 5, 2, 0, 0),
  ('Understanding Machine Learning: From Theory to Algorithms', 'Shai Shalev-Shwartz, Shai Ben-David', 9, 'A theoretical introduction to machine learning concepts and the algorithms built on them.', 'Rack I8 - Shelf 3', 'covers/ml_15.png', 5, 3, 0, 0),
  ('Data Mining: Concepts and Techniques', 'Jiawei Han, Micheline Kamber, Jian Pei', 9, 'Covers data preprocessing, pattern mining, classification, clustering and outlier detection.', 'Rack I8 - Shelf 1', 'covers/ml_16.png', 8, 5, 0, 0),
  ('Mathematics for Machine Learning', 'Marc Peter Deisenroth, A. Aldo Faisal, Cheng Soon Ong', 9, 'Teaches the linear algebra, calculus and probability needed for machine learning.', 'Rack I9 - Shelf 1', 'covers/ml_17.png', 6, 6, 0, 0),
  ('Feature Engineering for Machine Learning', 'Alice Zheng, Amanda Casari', 9, 'Describes practical techniques for turning raw data into features that models can use.', 'Rack I9 - Shelf 1', 'covers/ml_18.png', 5, 5, 0, 0),
  ('Grokking Deep Learning', 'Andrew W. Trask', 9, 'Builds a neural network from scratch to explain how deep learning works in plain language.', 'Rack I10 - Shelf 1', 'covers/ml_19.png', 5, 1, 0, 0),
  ('Learning from Data', 'Yaser S. Abu-Mostafa, Malik Magdon-Ismail, Hsuan-Tien Lin', 9, 'A short course on the theory and practice of machine learning.', 'Rack I10 - Shelf 2', 'covers/ml_20.png', 5, 5, 0, 0);

COMMIT;



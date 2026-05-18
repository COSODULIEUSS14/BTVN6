-- =================================================================
-- 1. KHỞI TẠO CẤU TRÚC BẢNG VÀ DỮ LIỆU MẪU BAN ĐẦU
-- =================================================================
DROP TABLE IF EXISTS Products;
DROP TABLE IF EXISTS Wallets;

-- Tạo bảng Thiết bị y tế (Products)
CREATE TABLE Products (
    product_id INT PRIMARY KEY,
    product_name VARCHAR(100) NOT NULL,
    stock_quantity INT NOT NULL,
    unit_price DECIMAL(18,2) NOT NULL
);

-- Tạo bảng Ví điện tử của bệnh nhân (Wallets)
CREATE TABLE Wallets (
    patient_id INT PRIMARY KEY,
    balance DECIMAL(18,2) NOT NULL,
    status VARCHAR(20) NOT NULL -- 'Active' hoặc 'Inactive'
);

-- CHÈN DỮ LIỆU MẪU ĐỂ PHỤC VỤ 4 KỊCH BẢN KIỂM THỬ
-- Sản phẩm 101: Máy đo huyết áp, Tồn kho: 5 cái, Giá: 1.000.000đ/cái
INSERT INTO Products VALUES (101, 'Blood Pressure Monitor', 5, 1000000.00);

-- Bệnh nhân 10: Tài khoản chuẩn, Ví hoạt động, Số dư: 3.000.000đ
INSERT INTO Wallets VALUES (10, 3000000.00, 'Active');

-- Bệnh nhân 20: Tài khoản nghèo, Ví hoạt động, Số dư: 500.000đ
INSERT INTO Wallets VALUES (20, 500000.00, 'Active');

-- Bệnh nhân 30: Tài khoản gian lận, Ví đã bị khóa ('Inactive'), Số dư: 10.000.000đ
INSERT INTO Wallets VALUES (30, 10000000.00, 'Inactive');


-- =================================================================
-- 2. TRIỂN KHAI STORED PROCEDURE ĐỒNG BỘ GIAO DỊCH
-- =================================================================
DROP PROCEDURE IF EXISTS ProcessEquipmentPurchase;

DELIMITER //
CREATE PROCEDURE ProcessEquipmentPurchase(
    IN p_patient_id INT,
    IN p_product_id INT,
    IN p_quantity INT,
    OUT p_status_message VARCHAR(255)
)
BEGIN
    -- Khai báo các biến cục bộ
    DECLARE v_stock INT;
    DECLARE v_price DECIMAL(18,2);
    DECLARE v_balance DECIMAL(18,2);
    DECLARE v_wallet_status VARCHAR(20);
    DECLARE v_total_amount DECIMAL(18,2);

    -- MỐC BẪY LỖI HỆ THỐNG: Hoàn tác tự động nếu có lỗi phần cứng/hệ thống đột ngột
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_status_message = 'Thất bại: Lỗi hệ thống phát sinh ngoài dự kiến!';
    END;

    -- MỐC KHỞI TẠO: Bắt đầu khối giao dịch an toàn
    START TRANSACTION;

    -- Lấy thông tin Tồn kho và Đơn giá của thiết bị
    SELECT stock_quantity, unit_price INTO v_stock, v_price 
    FROM Products 
    WHERE product_id = p_product_id;

    -- RÀNG BUỘC 1: Kiểm tra lỗi Out of stock (Kho không đủ hàng hoặc sản phẩm không tồn tại)
    IF v_stock IS NULL OR v_stock < p_quantity THEN
        SET p_status_message = 'Thất bại: Kho không đủ sản phẩm';
        ROLLBACK;

    ELSE
        -- Lấy thông tin Số dư và Trạng thái ví của bệnh nhân
        SELECT balance, status INTO v_balance, v_wallet_status 
        FROM Wallets 
        WHERE patient_id = p_patient_id;

        -- RÀNG BUỘC 3: Kiểm tra lỗi Locked Account (Ví đang bị khóa)
        IF v_wallet_status = 'Inactive' THEN
            SET p_status_message = 'Thất bại: Ví đang bị khóa';
            ROLLBACK;

        ELSE
            -- Tính toán Thành tiền đơn hàng
            SET v_total_amount = p_quantity * v_price;

            -- RÀNG BUỘC 2: Kiểm tra lỗi Insufficient funds (Số dư ví không đủ)
            IF v_balance < v_total_amount THEN
                SET p_status_message = 'Thất bại: Số dư ví không đủ';
                ROLLBACK;

            ELSE
                -- THỰC THI THAO TÁC 1: Trừ số lượng tồn kho trong bảng Products
                UPDATE Products 
                SET stock_quantity = stock_quantity - p_quantity 
                WHERE product_id = p_product_id;

                -- THỰC THI THAO TÁC 2: Trừ tiền vào số dư ví của bệnh nhân
                UPDATE Wallets 
                SET balance = balance - v_total_amount 
                WHERE patient_id = p_patient_id;

                -- MỐC XÁC NHẬN: Lưu vĩnh viễn thay đổi vào Cơ sở dữ liệu
                COMMIT;
                SET p_status_message = 'Thành công: Đã xử lý đơn hàng';
            END IF;
        END IF;
    END IF;
END //
DELIMITER ;


-- =================================================================
-- 3. NGHIỆM THU & KIỂM THỬ (TEST CASES)
-- =================================================================
-- Khai báo biến cục bộ của phiên làm việc để hứng thông báo trạng thái
SET @response_msg = '';

-- -----------------------------------------------------------------
-- KỊCH BẢN 1: Mua hàng HỢP LỆ
-- (Bệnh nhân 10 mua 2 máy huyết áp = 2.000.000đ. Ví có 3.000.000đ, Kho có 5 cái)
-- -----------------------------------------------------------------
CALL ProcessEquipmentPurchase(10, 101, 2, @response_msg);
SELECT @response_msg AS 'Kết quả Kịch bản 1'; 
-- Mong đợi: "Thành công: Đã xử lý đơn hàng"

-- Kiểm tra DB thực tế sau Case 1: Kho giảm từ 5 còn 3. Ví giảm từ 3tr còn 1tr.
SELECT * FROM Products WHERE product_id = 101;
SELECT * FROM Wallets WHERE patient_id = 10;


-- -----------------------------------------------------------------
-- KỊCH BẢN 2: Lỗi Out of stock (Kho không đủ sản phẩm)
-- (Bệnh nhân 10 tiếp tục mua 4 máy huyết áp, nhưng lúc này kho chỉ còn lại 3 cái)
-- -----------------------------------------------------------------
CALL ProcessEquipmentPurchase(10, 101, 4, @response_msg);
SELECT @response_msg AS 'Kết quả Kịch bản 2'; 
-- Mong đợi: "Thất bại: Kho không đủ sản phẩm"

-- Kiểm tra DB thực tế: Dữ liệu kho giữ nguyên không đổi (vẫn bằng 3)
SELECT * FROM Products WHERE product_id = 101;


-- -----------------------------------------------------------------
-- KỊCH BẢN 3: Lỗi Insufficient funds (Số dư ví không đủ)
-- (Bệnh nhân 20 muốn mua 1 máy huyết áp giá 1.000.000đ, nhưng ví chỉ có 500.000đ)
-- -----------------------------------------------------------------
CALL ProcessEquipmentPurchase(20, 101, 1, @response_msg);
SELECT @response_msg AS 'Kết quả Kịch bản 3'; 
-- Mong đợi: "Thất bại: Số dư ví không đủ"

-- Kiểm tra DB thực tế: Ví của BN 20 không bị trừ tiền âm, kho không bị giảm
SELECT * FROM Wallets WHERE patient_id = 20;


-- -----------------------------------------------------------------
-- KỊCH BẢN 4: Lỗi Locked Account (Ví đang bị khóa)
-- (Bệnh nhân 30 có 10.000.000đ, muốn mua 1 máy huyết áp nhưng ví đang bị 'Inactive')
-- -----------------------------------------------------------------
CALL ProcessEquipmentPurchase(30, 101, 1, @response_msg);
SELECT @response_msg AS 'Kết quả Kịch bản 4'; 
-- Mong đợi: "Thất bại: Ví đang bị khóa"

-- Kiểm tra DB thực tế: Tài khoản bị khóa thì không được thực thi bất kỳ cập nhật nào
SELECT * FROM Wallets WHERE patient_id = 30;
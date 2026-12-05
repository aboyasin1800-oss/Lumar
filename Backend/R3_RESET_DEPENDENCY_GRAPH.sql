SET NOCOUNT ON;
SELECT fk.name AS foreign_key_name,
       SCHEMA_NAME(fk.schema_id) AS schema_name,
       OBJECT_NAME(fk.parent_object_id) AS child_table,
       COL_NAME(fkc.parent_object_id, fkc.parent_column_id) AS child_column,
       OBJECT_NAME(fk.referenced_object_id) AS parent_table,
       COL_NAME(fkc.referenced_object_id, fkc.referenced_column_id) AS parent_column,
       CASE WHEN c.is_nullable=1 THEN 1 ELSE 0 END AS child_column_is_nullable,
       CASE WHEN EXISTS (
           SELECT 1
           FROM sys.check_constraints cc
           WHERE cc.parent_object_id = c.object_id
             AND cc.definition LIKE N'%[' + c.name + N']%'
       ) THEN 1 ELSE 0 END AS child_column_in_check_constraint,
       fk.delete_referential_action_desc AS delete_referential_action
FROM sys.foreign_keys fk
JOIN sys.foreign_key_columns fkc ON fk.object_id = fkc.constraint_object_id
JOIN sys.tables child_table ON child_table.object_id = fk.parent_object_id
JOIN sys.columns c ON c.object_id = fkc.parent_object_id AND c.column_id = fkc.parent_column_id
ORDER BY OBJECT_NAME(fk.parent_object_id), fk.name, fkc.constraint_column_id;

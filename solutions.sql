
USE TurnBasedRPG;

/* 1 */
SELECT
    u.PasswordHash,
    COUNT(*) AS UsersWithThisPassword,
    STRING_AGG(CONCAT(u.Id, ':', u.UserName), ', ') AS UserList
FROM dbo.Users u
GROUP BY u.PasswordHash
HAVING COUNT(*) > 1;

/* 2 */
SELECT
    COALESCE(u.CountryCode, '??') AS CountryCode,
    COUNT(*) AS UsersRegisteredNoCharacter
FROM dbo.Users u
LEFT JOIN dbo.Characters c
    ON c.UserId = u.Id
WHERE c.CharacterId IS NULL
GROUP BY COALESCE(u.CountryCode, '??');

/* 3 */
SELECT
    CASE
        WHEN c.[Level] BETWEEN 1 AND 40 THEN '1-40 (Beginner)'
        WHEN c.[Level] BETWEEN 41 AND 70 THEN '41-70 (Advanced)'
        WHEN c.[Level] BETWEEN 71 AND 80 THEN '71-80 (Expert)'
        WHEN c.[Level] BETWEEN 81 AND 99 THEN '81-99 (Master)'
    END AS LevelBracket,
    COUNT(*) AS CharacterCount
FROM dbo.Characters c
WHERE c.[Level] BETWEEN 1 AND 99
GROUP BY
    CASE
        WHEN c.[Level] BETWEEN 1 AND 40 THEN '1-40 (Beginner)'
        WHEN c.[Level] BETWEEN 41 AND 70 THEN '41-70 (Advanced)'
        WHEN c.[Level] BETWEEN 71 AND 80 THEN '71-80 (Expert)'
        WHEN c.[Level] BETWEEN 81 AND 99 THEN '81-99 (Master)'
    END;

/* 4 */
SELECT
    u.Id AS UserId,
    u.UserName,
    c.CharacterId,
    c.CharacterCustomName,
    c.[Level],
    c.UnallocatedPoints,
    (c.Strength + c.Dexterity + c.Speed + c.Vitality) AS AllocatedStats,
    (c.Strength + c.Dexterity + c.Speed + c.Vitality + c.UnallocatedPoints) AS GeneratedPoints
FROM dbo.Characters c
JOIN dbo.Users u
    ON u.Id = c.UserId
ORDER BY c.UnallocatedPoints DESC;

SELECT
    u.Id AS UserId,
    u.UserName,
    SUM(c.UnallocatedPoints) AS TotalUnallocatedPoints,
    SUM(c.Strength + c.Dexterity + c.Speed + c.Vitality + c.UnallocatedPoints) AS TotalGeneratedPoints,
    CAST(
        1.0 * SUM(c.UnallocatedPoints)
        / NULLIF(SUM(c.Strength + c.Dexterity + c.Speed + c.Vitality + c.UnallocatedPoints), 0)
        AS decimal(6,4)
    ) AS UnusedShare
FROM dbo.Users u
JOIN dbo.Characters c
    ON c.UserId = u.Id
GROUP BY u.Id, u.UserName
ORDER BY TotalUnallocatedPoints DESC;

/* 5 */
WITH U AS (
    SELECT
        Id,
        UserName,
        Mail,
        LOWER(UserName) AS UserName_l,
        LOWER(LEFT(Mail, CHARINDEX('@', Mail) - 1)) AS EmailPrefix_l
    FROM dbo.Users
),
M AS (
    SELECT
        u.Id AS UserId,
        u.UserName,
        u.Mail,
        c.[Level]
    FROM U u
    JOIN dbo.Characters c
        ON c.UserId = u.Id
    WHERE
        LOWER(c.CharacterCustomName) LIKE '%' + u.UserName_l + '%'
        OR LOWER(c.CharacterCustomName) LIKE '%' + u.EmailPrefix_l + '%'
)
SELECT
    UserId,
    UserName,
    Mail,
    MAX([Level]) AS MaxLevelReached,
    COUNT(*) AS MatchingCharacters
FROM M
GROUP BY UserId, UserName, Mail
ORDER BY MaxLevelReached DESC;

/* 6 */
WITH Weakest AS (
    SELECT TOP (1)
        RewardExp
    FROM dbo.Foes
    ORDER BY RewardExp ASC
)
SELECT
    c.CharacterId,
    c.CharacterCustomName,
    c.[Level],
    c.Experience,
    lr.ExperienceRequired,
    c.Experience + w.RewardExp AS ExpAfterKill
FROM dbo.Characters c
JOIN Weakest w
    ON 1 = 1
JOIN dbo.LevelRequirements lr
    ON lr.[Level] = c.[Level] + 1
WHERE c.Experience + w.RewardExp >= lr.ExperienceRequired;

/* 7 */
WITH Boss AS (
    SELECT TOP (1)
        HP,
        Speed
    FROM dbo.Foes
    WHERE [Level] = 100
),
BestWeapon AS (
    SELECT
        c.CharacterId,
        c.UserId,
        c.CharacterCustomName,
        c.[Level],
        c.Speed AS CharSpeed,
        CAST(
            (w.BaseDamage + (c.Strength * w.StrScaling) + (c.Dexterity * w.DexScaling))
            * w.AttackCountPerTurn
            AS decimal(18,2)
        ) AS DamagePerTurn,
        ROW_NUMBER() OVER (
            PARTITION BY c.CharacterId
            ORDER BY
                (w.BaseDamage + (c.Strength * w.StrScaling) + (c.Dexterity * w.DexScaling))
                * w.AttackCountPerTurn DESC
        ) AS rn
    FROM dbo.Characters c
    JOIN dbo.Inventory i
        ON i.CharacterId = c.CharacterId
    JOIN dbo.Weapons w
        ON w.Id = i.WeaponId
),
TopTen AS (
    SELECT TOP (10)
        bw.*
    FROM BestWeapon bw
    CROSS JOIN Boss b
    WHERE bw.rn = 1
      AND bw.CharSpeed > b.Speed
    ORDER BY bw.DamagePerTurn DESC
),
Team AS (
    SELECT SUM(DamagePerTurn) AS TeamDamage
    FROM TopTen
)
SELECT
    b.HP AS BossHP,
    t.TeamDamage AS TeamDamagePerRound,
    CASE
        WHEN b.HP - t.TeamDamage < 0 THEN 0
        ELSE b.HP - t.TeamDamage
    END AS BossHPAfterFirstRound,
    CEILING(1.0 * b.HP / NULLIF(t.TeamDamage, 0)) AS MinRoundsToDefeatBoss
FROM Boss b
CROSS JOIN Team t;

import zipfile, sys, os, random
out=sys.argv[1]
random.seed(1)
words=["hồ sơ","quyết định","báo cáo","tài liệu","hợp đồng","biên bản","ảnh","scan","phụ lục","công văn"]
with zipfile.ZipFile(out,"w",zipfile.ZIP_DEFLATED) as z:
    n=0
    for a in range(50):
        for b in range(40):
            for c in range(50):
                name=f"{words[a%10]} {a}/{words[b%10]} {b}/{random.choice(words)} {c}.txt"
                z.writestr(name, f"noi dung {n} quyết định số {n}\n"*3); n+=1
print(n)

import sys

ROWS = [
    {"sku": "A1", "name": "Widget", "stock": 12},
    {"sku": "B2", "name": "Gadget", "stock": 0},
]


def main(argv):
    for row in ROWS:
        print(f"{row['sku']:<4} {row['name']:<8} {row['stock']:>3}")


if __name__ == "__main__":
    main(sys.argv[1:])
